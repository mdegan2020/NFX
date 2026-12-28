"""Build the eight NFX technical manuals with pdfLaTeX and Python 3.10+."""

from __future__ import annotations

import argparse
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
WORK = ROOT / "artifacts" / "manuals"
PDF = ROOT / "output" / "pdf"
VOLUMES = (
    "NFX-Requirements",
    "NFX-MATLAB-Guide",
    "NFX-Native-Guide",
    "NFX-Build",
    "NFX-MATLAB-Test-Plan",
    "NFX-Native-Test-Plan",
    "NFX-Coverage",
    "NFX-Web",
)
SPECIAL = {
    "&": r"\&", "%": r"\%", "$": r"\$", "#": r"\#", "_": r"\_",
    "{": r"\{", "}": r"\}", "~": r"\textasciitilde{}",
    "^": r"\textasciicircum{}", "\\": r"\textbackslash{}",
}


def escape(text: str) -> str:
    return "".join(SPECIAL.get(c, c) for c in text)


def revision() -> str:
    if not (ROOT / ".git").exists() or not shutil.which("git"):
        return "source export"
    rev = subprocess.check_output(
        ["git", "rev-parse", "--short=12", "HEAD"], cwd=ROOT, text=True).strip()
    changed = subprocess.check_output(
        ["git", "status", "--porcelain", "--untracked-files=normal"], cwd=ROOT)
    return rev + (" + local edits" if changed else "")


def product_version() -> str:
    source = (ROOT / "src/+nfx/version.m").read_text(encoding="utf-8")
    versions = re.findall(r"^    value = '([0-9]+\.[0-9]+\.[0-9]+(?:-[\w.-]+)?)';",
                          source, re.MULTILINE)
    if len(versions) != 1:
        raise ValueError("Cannot read a unique NFX product version")
    return versions[0]


def save(name: str, body: list[str]) -> None:
    (WORK / name).write_text("\n".join(body) + "\n", encoding="utf-8")


def check_traces() -> None:
    """Check the authored matrix against requirements, plans and test files."""
    def source(volume: str) -> str:
        return (HERE / f"NFX-{volume}.tex").read_text(encoding="utf-8")

    requirements = source("Requirements")
    plans = source("MATLAB-Test-Plan") + "\n" + source("Native-Test-Plan")

    def identifiers(command: str, body: str) -> set[str]:
        values = re.findall(r"^\\" + command + r"\{([^{}]*)\}", body, re.MULTILINE)
        if not values or len(set(values)) != len(values):
            raise ValueError(f"Missing or duplicate {command} identifiers")
        return set(values)

    req = identifiers("req", requirements)
    cases = identifiers("caseplan", plans)
    rows = re.findall(r"^\\trace\{([^{}]+)\}\{([^{}]+)\}\{([^{}]+)\}$",
                      requirements, re.MULTILINE)
    used, mapped = set(), set()
    for key, names, tests in rows:
        if key in mapped:
            raise ValueError(f"Duplicate verification row for {key}")
        mapped.add(key)
        used.update(c.strip() for c in names.split(","))
        for name in tests.replace(r"\_", "_").split(","):
            name = name.strip()
            if re.fullmatch(r"\w+Test", name):
                path = ROOT / "tests" / "nfx" / (name + ".m")
            elif name == "test_release.py":
                path = ROOT / "tests" / "release" / name
            elif re.fullmatch(r"\w+_tests\.cpp", name):
                path = ROOT / "native" / "tests" / name
            else:
                raise ValueError(f"Unrecognized test name for {key}: {name}")
            if not path.is_file():
                raise ValueError(f"Missing verification source for {key}: {path}")
    if req != mapped or cases != used:
        raise ValueError(f"Unmatched requirements {req ^ mapped} or cases {cases ^ used}")
    print(f"Matched {len(req)} requirements to {len(cases)} test cases")


def catalog() -> None:
    """Use the first help line, preserving class names and inheritance."""
    owners = (("File", "F"), ("ImageSegment", "I"), ("TextSegment", "T"))
    lookups = {}
    for file, label in owners:
        text = (ROOT / "src" / "+nfx" / f"{file}.m").read_text(encoding="utf-8-sig")
        names = re.findall(r"function\s+\[tre,\s*ok,\s*status\]\s*=\s*(\w+)\(obj,\s*index,", text)
        lookups[label] = set(names)
    groups = defaultdict(list)
    for path in sorted((ROOT / "src" / "+nfx").glob("*.m"), key=lambda p: p.name.lower()):
        text = path.read_text(encoding="utf-8-sig")
        declaration = text.splitlines()[0]
        if "Hidden" in declaration:
            continue
        if re.search(r"<\s*nfx\.(TRE|MetadataWrapper)\b", declaration):
            group = "Concrete tagged record extensions"
        elif "< nfx.SensorDES" in declaration:
            group = "Typed sensor data extensions"
        else:
            group = "Containers, helpers and base types"
        help_line = re.search(r"^\s*%\s*\w+\s*-\s*([^\n]+)", text, re.MULTILINE)
        if not help_line:
            raise ValueError(f"Missing summary for {path.name}")
        desc = help_line.group(1).strip()
        if "Abstract" in declaration:
            desc += " (abstract)"
        groups[group].append((path.stem, desc))
    lines = []
    for group in ("Containers, helpers and base types", "Typed sensor data extensions",
                  "Concrete tagged record extensions"):
        entries = groups[group]
        if not entries:
            raise ValueError("Cannot inventory the MATLAB package")
        tags = group == "Concrete tagged record extensions"
        lines.extend([r"\subsection{" + group + " (" + str(len(entries)) + ")}",
                      r"\begingroup\small"])
        if tags:
            lines.extend([
                r"\begin{longtable}{@{}P{.94in}P{.84in}P{4.36in}@{}}",
                r"\toprule\thd{Tag}&\thd{Lookup}&\thd{Purpose}\\\midrule\endhead"])
        else:
            lines.extend([
                r"\begin{longtable}{@{}P{1.92in}P{4.40in}@{}}",
                r"\toprule\thd{Package name}&\thd{Purpose}\\\midrule\endhead"])
        lines.append(r"\bottomrule\endfoot")
        for name, desc in entries:
            column = ""
            if tags:
                found = " ".join(k for k, names in lookups.items() if name in names)
                if not found:
                    raise ValueError(f"No direct lookup found for {name}")
                column = r"\textsf{" + found + "}&"
            lines.append(r"\texttt{" + escape(name) + "}&" + column + escape(desc) + r"\\")
        lines.extend([r"\end{longtable}", r"\endgroup"])
    save("nfxcatalog.tex", lines)


def line_map(path: Path, native: bool) -> tuple[dict, str]:
    """Count each product file and line once across classes and modules."""
    root = ET.parse(path).getroot()
    if root.tag != "coverage":
        raise ValueError(f"Expected Cobertura coverage XML in {path}")
    hits = defaultdict(dict)
    limits = {}
    product = (ROOT / ("native" if native else "src/+nfx")).resolve()
    for cls in root.findall(".//class"):
        name = cls.get("filename", "").replace("\\", "/")
        if ".." in name.split("/"):
            raise ValueError(f"Ambiguous source path in {path}: {name}")
        if native:
            name = ("/" + name).rsplit("/native/", 1)[-1].lstrip("/")
            if not name.startswith(("src/", "include/")):
                continue
        else:
            if "/+nfx/" in "/" + name:
                name = ("/" + name).rsplit("/+nfx/", 1)[-1]
            if not name.endswith(".m"):
                continue
        file = (product / name).resolve()
        if not file.is_relative_to(product) or not file.is_file():
            raise ValueError(f"Unknown product source in {path}: {name}")
        name = file.relative_to(product).as_posix()
        if name not in limits:
            limits[name] = len(file.read_bytes().splitlines())
        for line in cls.findall("./lines/line"):
            number = int(line.attrib["number"])
            count = int(line.attrib["hits"])
            if not 1 <= number <= limits[name] or count < 0:
                raise ValueError(f"Invalid line {number} or hit count for {name} in {path}")
            hits[name][number] = max(hits[name].get(number, 0), count)
    if not hits or not any(any(lines.values()) for lines in hits.values()):
        raise ValueError(f"No executed product lines found in {path}")
    epoch = float(root.attrib["timestamp"])
    if epoch > 1e11:  # Some Cobertura producers use milliseconds.
        epoch /= 1000
    stamp = datetime.fromtimestamp(epoch, tz=timezone.utc)
    return hits, stamp.strftime("%Y-%m-%d %H:%M") + (" UTC" if native else " (XML)")


def totals(hits: dict) -> tuple[int, int]:
    covered = sum(sum(n > 0 for n in lines.values()) for lines in hits.values())
    return covered, sum(len(lines) for lines in hits.values())


def numbers(hits: dict) -> str:
    yes, all_lines = totals(hits)
    return f"{yes:,} & {all_lines:,} & {100 * yes / all_lines:.1f}" + r"\%"


def verify_sources(data: dict, native: bool) -> int:
    """Require the same application and test files as the measured checkout."""
    if native:
        selected = ["native/CMakeLists.txt"]
        folders = ("native/include", "native/src", "native/tests")
        extensions = (".cpp", ".hpp")
    else:
        selected = ["runTests.m", "runCoderTests.m", "exportCoderTests.m",
                    "compareReaderBenchmarks.m", "runReaderBenchmarks.m", "runReaderEndurance.m"]
        folders = ("src/+nfx", "tests/nfx", "tests/performance", "examples", "coder-tests")
        extensions = (".m",)
    for folder in folders:
        for source in (ROOT / folder).rglob("*"):
            if source.suffix in extensions and source.is_file():
                selected.append(source.relative_to(ROOT).as_posix())
    hashes = {entry["path"]: entry["sha256"] for entry in data["sources"]}
    if len(hashes) != len(data["sources"]) or set(selected) != hashes.keys():
        raise ValueError("The measured source set changed. Regenerate coverage.")
    for name in selected:
        if hashes[name] != hashlib.sha256((ROOT / name).read_bytes()).hexdigest():
            raise ValueError(f"{name} changed after measurement. Regenerate coverage.")
    return len(hashes)


def execution_record(xml: Path, *, publish: bool = True) -> dict | None:
    """Publish class totals only for the matching instrumented execution."""
    path = xml.with_name("execution.json")
    if not path.exists():
        return
    data = json.loads(path.read_text(encoding="utf-8"))
    expected = hashlib.sha256(xml.read_bytes()).hexdigest()
    if data.get("report") != expected:
        raise ValueError("Stale execution.json. Regenerate the matched run with runManualCoverage.")
    checked = verify_sources(data, native=False)
    classes = data["classes"]
    if isinstance(classes, dict):
        classes = [classes]
    names = set()
    total = 0
    rows = []
    for row in classes:
        name, count = row["name"], row["passed"]
        if (not re.fullmatch(r"\w+Test", name) or name in names
                or type(count) is not int or count < 1
                or not (ROOT / "tests" / "nfx" / f"{name}.m").is_file()):
            raise ValueError(f"Invalid test result in {path}: {name}")
        names.add(name)
        total += count
        rows.append((name, count))
    counts = data["passed"], data["failed"], data["incomplete"]
    if not total or any(type(n) is not int for n in counts) or counts != (total, 0, 0):
        raise ValueError("Expected complete, successful MATLAB class totals")
    settings = (("OpenJPEG CLI", "cli"), ("OpenJPEG MEX", "codec"),
                ("Reader MEX", "reader"), ("Large-data cases", "large"))
    for _, key in settings:
        if type(data[key]) is not bool:
            raise ValueError(f"Invalid {key} flag")
    corpus = data["corpus"]
    if not isinstance(corpus, str) or (corpus and not re.fullmatch("[0-9a-f]{64}", corpus)):
        raise ValueError("Malformed corpus digest")
    if type(data.get("source_only", False)) is not bool or (
            data.get("source_only") and any(data[k] for k in ("reader", "codec", "cli"))):
        raise ValueError("Inconsistent source-only record")
    if not publish:
        return data
    env = escape(data["matlab"]) + r"\quad / \quad " + escape(data["arch"])
    lines = [
        r"\folio{MATLAB execution record}{This selection produced the MATLAB line report. "
        r"The counts below include parameterized tests and integration cases.}",
        env + r"\par",
        r"\begin{tabularx}{\linewidth}{@{}Yrrr@{}}",
        r"\toprule\thd{Selection}&\thd{Passed}&\thd{Failed}&\thd{Incomplete}\\\midrule",
        f"{len(rows)} test classes & {total:,} & 0 & 0" + r"\\",
        r"\bottomrule\end{tabularx}",
        r"\subsection{Runner options}",
        r"\begin{tabularx}{\linewidth}{@{}Yl@{}}",
        r"\toprule\thd{Group}&\thd{Requested}\\\midrule",
    ]
    for label, key in settings:
        lines.append(label + " & " + ("Yes" if data[key] else "No") + r"\\")
    lines.extend([
        "External corpus & " + ("Yes" if corpus else "No") + r"\\",
        r"\bottomrule\end{tabularx}",
        r"\subsection{Inputs to this review}",
        f"The builder verified the XML digest and {checked} MATLAB source files. "
        "Each SHA-256 value reads from the first line to the second. "
        "The corpus digest identifies a manifest whose entries identify the individual files.",
    ])
    for label, value in (("MATLAB Cobertura XML", expected), ("Corpus manifest", corpus)):
        if value:
            lines.extend([r"\par\key{" + label + r"}\par",
                          r"\texttt{" + value[:32] + r"}\newline",
                          r"\texttt{" + value[32:] + r"}\par"])
    lines.extend([
        r"\callout{Scope of the count}{The options identify requested groups. "
        "Tests can use several backends or exercise a deliberate failure. "
        "A passing negative case is counted as a pass. Native CTest executables and "
        "separate performance observations are outside these counts.}",
        r"\clearpage\section{Results by MATLAB class}",
        r"\begingroup\footnotesize\renewcommand{\arraystretch}{1.00}",
        r"\begin{longtable}{@{}P{2.46in}r@{\hspace{.24in}}P{2.46in}r@{}}",
        r"\toprule\thd{Class}&\thd{Passed}&\thd{Class}&\thd{Passed}\\\midrule\endhead",
        r"\bottomrule\endfoot",
    ])
    rows.sort(key=lambda item: item[0].lower())
    split = (len(rows) + 1) // 2
    for i, (name, count) in enumerate(rows[:split]):
        right = " & "
        if i + split < len(rows):
            other, n = rows[i + split]
            right = f"{escape(other)} & {n}"
        lines.append(f"{escape(name)} & {count} & {right}" + r"\\")
    lines.extend([r"\end{longtable}", r"\endgroup"])
    save("nfxexecution.tex", lines)
    print(f"Matched {total} MATLAB passes across {len(rows)} classes")
    return data


def source_measurement(folder: Path) -> None:
    """Compare the primary MATLAB report with an isolated source-only run."""
    fallback = folder / "cobertura.xml"
    primary = ROOT / "coverage" / "nfx" / "cobertura.xml"
    if fallback.resolve() == primary.resolve():
        raise ValueError("Select a separate source-only coverage folder")
    main = execution_record(primary, publish=False)
    run = execution_record(fallback, publish=False)
    if not main or not run:
        raise ValueError("Both MATLAB selections need execution records")
    if run.get("source_only") is not True or any(run[k] for k in ("reader", "codec", "cli")):
        raise ValueError("Use runManualCoverage(SourceOnly=true, OpenJPEG='') without gateways")
    if main["corpus"] != run["corpus"]:
        raise ValueError("Use the same corpus manifest for both coverage runs")
    first, _ = line_map(primary, native=False)
    second, stamp = line_map(fallback, native=False)
    if (first.keys() != second.keys()
            or any(first[k].keys() != second[k].keys() for k in first)):
        raise ValueError("Different instrumented MATLAB lines. Match version and input files.")
    both = {k: {i: max(n, second[k][i]) for i, n in lines.items()}
            for k, lines in first.items()}
    left, total = totals(first)
    right, _ = totals(second)
    combined, _ = totals(both)
    pages = [
        r"\folio{MATLAB without accelerators}{This separate execution required both MEX "
        r"adapters to be absent from the MATLAB path. It excluded the OpenJPEG CLI group.}",
        escape(run["matlab"]) + r"\quad / \quad " + escape(run["arch"]) + r"\par",
        r"Report timestamp \quad " + stamp + r"\par",
        r"\subsection{Independent test selection}",
        f'{run["passed"]:,} tests passed. No test failed or was incomplete. '
        + ("The large-data group was requested. " if run["large"] else
           "The large-data group was excluded. ")
        + ("Both selections used the same corpus manifest." if run["corpus"] else
           "Both selections excluded the external corpus."),
        r"\par\key{Source-only Cobertura XML SHA-256}\par",
        r"\texttt{" + run["report"][:32] + r"}\newline",
        r"\texttt{" + run["report"][32:] + r"}\par",
        r"\subsection{Lines exercised by each selection}",
        r"\begin{tabularx}{\linewidth}{@{}Yrrr@{}}",
        r"\toprule\thd{Selection}&\thd{Hit}&\thd{Measured}&\thd{Rate}\\\midrule",
        "Primary MATLAB run & " + numbers(first) + r"\\",
        "Source only & " + numbers(second) + r"\\",
        r"\midrule\key{Either run} & " + numbers(both) + r"\\",
        r"\bottomrule\end{tabularx}",
        r"\begin{tabularx}{\linewidth}{@{}Yr@{}}",
        r"\toprule\thd{Overlap}&\thd{Line count}\\\midrule",
        f"Both selections & {left + right - combined:,}" + r"\\",
        f"Primary selection only & {combined - right:,}" + r"\\",
        f"Unique to the source-only run & {combined - left:,}" + r"\\",
        f"Neither selection & {total - combined:,}" + r"\\",
        r"\bottomrule\end{tabularx}",
        r"\subsection{How to interpret the difference}",
        "Both records match the checkout's MATLAB sources. The line sets are "
        "identical before counting hits. Differences reflect enabled test groups, "
        "host conditions and decoder selection. They cannot be attributed to one "
        "implementation from line counts alone.",
        r"\callout{Keep the denominators separate}{Class counts and the detailed MATLAB "
        "tables in this volume refer to the primary selection. Each test run has its own "
        "pass count. A repeated case can contribute to both.}",
    ]
    save("nfxsource.tex", pages)
    print(f'Source only: {run["passed"]} passes, {right}/{total} lines. '
          f'Either run: {combined}/{total} lines.')


def native_record(xml: Path) -> None:
    """Report the CTest selection that accompanied the MSVC coverage run."""
    path = xml.with_name("execution.json")
    if not path.exists():
        return
    junit = xml.with_name("ctest.xml")
    data = json.loads(path.read_text(encoding="utf-8-sig"))
    for key, file in (("ctest", junit), ("report", xml)):
        if data.get(key) != hashlib.sha256(file.read_bytes()).hexdigest():
            raise ValueError(f"Stale native execution record for {file}")
    checked = verify_sources(data, native=True)
    root = ET.parse(junit).getroot()
    cases = root.findall("./testcase")
    expected = {"native_reader": "Core and NC", "lossless_jpeg": "Predictive JPEG",
                "jpeg2000": "JPEG2000"}
    if (root.tag != "testsuite" or int(root.attrib["tests"]) != len(cases)
            or len(cases) != len(expected)
            or {item.attrib["name"] for item in cases} != expected.keys()
            or any(int(root.get(key, "0")) for key in ("failures", "errors", "skipped", "disabled"))
            or any(item.get("status") != "run" or item.find("failure") is not None
                   or item.find("skipped") is not None or item.find("error") is not None
                   for item in cases)):
        raise ValueError("Expected all three native CTest programs to run and pass")
    started = datetime.fromisoformat(root.attrib["timestamp"])
    lines = [
        r"\folio{Native execution record}{The standalone coverage build ran all three "
        "test programs. Each result represents one executable.}",
        r"\subsection{Build and selection}",
        r"\begin{tabularx}{\linewidth}{@{}P{1.70in}Y@{}}",
        r"\toprule\thd{Setting}&\thd{Value}\\\midrule",
        "Generator & " + escape(data["generator"]) + r"\\",
        "Target & " + escape(data["architecture"]) + " / "
        + escape(data["configuration"]) + r" with coverage instrumentation\\",
        "Build tool & " + escape(data["cmake"]) + r"\\",
        "CTest start & " + started.strftime("%Y-%m-%d %H:%M:%S") + r" (host time)\\",
        r"\bottomrule\end{tabularx}",
        r"\subsection{Standalone results}",
        r"\begin{tabularx}{\linewidth}{@{}P{1.70in}Yr@{}}",
        r"\toprule\thd{CTest name}&\thd{Scope}&\thd{Result}\\\midrule",
    ]
    for name, scope in expected.items():
        lines.append(r"\texttt{" + escape(name) + "} & " + scope + r" & Pass\\")
    lines.extend([
        r"\bottomrule\end{tabularx}",
        r"\subsection{Inputs to this review}",
        "The helper runs CTest before collecting source measurements from the same "
        f"build. The builder verified {checked} source and build files and the two "
        "SHA-256 digests below. Read each value across two lines.",
    ])
    for label, key in (("Merged native Cobertura XML", "report"), ("CTest JUnit XML", "ctest")):
        digest = data[key]
        lines.extend([r"\par\key{" + label + r"}\par",
                      r"\texttt{" + digest[:32] + r"}\newline",
                      r"\texttt{" + digest[32:] + r"}\par"])
    lines.extend([
        r"\callout{Scope of the result}{The optimized and AddressSanitizer runs "
        "have their own logs. The measurement here does not establish their outcome. "
        "The MATLAB record covers gateway integration when those groups were selected.}",
    ])
    save("nfxnative.tex", lines)
    print("Matched 3 CTest passes to the native coverage build")


def focus_lines(hits: dict) -> None:
    """Show the primary run's misses in the areas discussed in the volume."""
    groups = (
        ("SOURCB", ["SOURCB.m"]),
        ("SNSPSB", ["SNSPSB.m"]),
        ("MITOCA", ["MITOCA.m"]),
        ("SENSRB", ["SENSRB.m"]),
        ("ENGRDA", ["ENGRDA.m"]),
        ("BANDSB", ["BANDSB.m"]),
        ("File and TextSegment (all methods)", ["File.m", "TextSegment.m"]),
        ("Record display", ["private/displayTRERecords.m"]),
        ("Whole-file loader", ["+internal/loadReadFile.m"]),
    )
    lines = [
        r"\subsection{Selected MATLAB files}",
        r"\begin{tabularx}{\linewidth}{@{}Yrrr@{}}",
        r"\toprule\thd{File group}&\thd{Hit}&\thd{Missed}&\thd{Measured}\\\midrule",
    ]
    for title, names in groups:
        if not set(names).issubset(hits):
            lines.append(title + r" & \multicolumn{3}{r}{Missing from report}\\")
            continue
        covered, total = totals({key: hits[key] for key in names})
        lines.append(f"{title} & {covered:,} & {total-covered:,} & {total:,}" + r"\\")
    lines.extend([r"\bottomrule\end{tabularx}"])
    save("nfxwatch.tex", lines)


def measurement() -> None:
    execution_record(ROOT / "coverage" / "nfx" / "cobertura.xml")
    native_record(ROOT / "coverage" / "native" / "cobertura.xml")
    summary, detail = [], []
    for key, label, native in (("nfx", "MATLAB", False), ("native", "Native C++", True)):
        source = ROOT / "coverage" / key / "cobertura.xml"
        hits, stamp = line_map(source, native)
        if not native:
            focus_lines(hits)
        groups = defaultdict(dict)
        for name, lines in hits.items():
            group = name.split("/")[0] if "/" in name else "Package root"
            groups[group][name] = lines
        yes, total = totals(hits)
        print(f"{label}: {yes}/{total} unique lines across {len(hits)} files ({stamp})")
        summary.extend([r"\subsection{" + label + "}", r"Report timestamp \quad " + stamp +
                        r"\quad / \quad " + str(len(hits)) + " measured files.",
                        r"\begin{tabularx}{\linewidth}{@{}Yrrr@{}}",
                        r"\toprule\thd{Source group}&\thd{Hit}&\thd{Measured}&\thd{Rate}\\\midrule"])
        for group, part in sorted(groups.items()):
            summary.append(escape(group) + " & " + numbers(part) + r"\\")
        summary.extend([r"\midrule\key{Total} & " + numbers(hits) + r"\\",
                        r"\bottomrule\end{tabularx}"])
        gaps = sorted(((len(lines) - sum(n > 0 for n in lines.values()), name)
                       for name, lines in hits.items()), reverse=True)
        summary.append(r"\smallskip\key{Largest uncovered counts}\par")
        if not gaps[0][0]:
            summary.append(r"All measured lines in these files were reached.\par")
        for missing, name in gaps[:4]:
            if missing:
                unit = "line" if missing == 1 else "lines"
                summary.append(r"{\small\texttt{" + escape(name) + r"}\hfill "
                               + f"{missing:,} {unit}" + r"\par")
        detail.extend([r"\clearpage\section{" + label + " file measurements}",
                       r"\begingroup\footnotesize",
                       r"\begin{longtable}{@{}P{4.10in}rrr@{}}",
                       r"\toprule\thd{Source file}&\thd{Hit}&\thd{Measured}&\thd{Rate}\\"
                       r"\midrule\endhead", r"\bottomrule\endfoot"])
        for name, lines in sorted(hits.items(), key=lambda pair: pair[0].lower()):
            detail.append(r"\texttt{" + escape(name) + "} & " +
                          numbers({name: lines}) + r"\\")
        detail.extend([r"\end{longtable}", r"\endgroup"])
    save("nfxmetrics.tex", summary)
    save("nfxlines.tex", detail)


def build(engine: str, miktex: bool, name: str) -> Path:
    args = [engine, "-interaction=nonstopmode", "-halt-on-error",
            "-file-line-error", "-no-shell-escape"]
    if miktex:
        args.insert(1, "--disable-installer")
    args.append(f"{name}.tex")
    prev = None
    for _ in range(5):
        log = WORK / f"{name}.txt"
        with log.open("wb") as dest:
            result = subprocess.run(args, cwd=WORK, stdout=dest, stderr=subprocess.STDOUT)
        if result.returncode:
            raise RuntimeError(f"pdfLaTeX failed. Inspect {log}")
        diagnostics = (WORK / f"{name}.log").read_text(encoding="utf-8", errors="replace")
        state = tuple((WORK / f"{name}.{ext}").read_bytes() for ext in ("aux", "toc", "out"))
        if prev == state and "Rerun to get" not in diagnostics:
            break
        prev = state
    else:
        raise RuntimeError(f"Cross-references did not settle for {name}")
    if re.search(r"Overfull \\[hv]box|undefined references|Reference .* undefined|"
                 r"destination with the same identifier|Missing character:", diagnostics):
        raise RuntimeError(f"Resolve layout or reference errors in {WORK / (name + '.log')}")
    result = WORK / f"{name}.pdf"
    if not result.is_file() or not result.stat().st_size:
        raise RuntimeError(f"No PDF produced for {name}")
    print(f"Compiled {result.name}")
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--coverage", action="store_true",
                        help="Read both local product Cobertura reports")
    parser.add_argument("--source-coverage", type=Path, metavar="FOLDER",
                        help="Add a comparable no-MEX MATLAB report and execution record")
    parser.add_argument("--web-only", action="store_true",
                        help="Build just the separately versioned browser guide")
    args = parser.parse_args()
    if args.source_coverage is not None and not args.coverage:
        parser.error("--source-coverage requires --coverage")
    if args.web_only and args.coverage:
        parser.error("--web-only uses a separate test procedure from --coverage")
    if not args.web_only:
        check_traces()
    engine = shutil.which("pdflatex")
    if not engine:
        parser.error("Put pdflatex on PATH first.")
    version = subprocess.check_output([engine, "--version"], text=True, errors="replace")
    global WORK
    WORK.mkdir(parents=True, exist_ok=True)
    WORK = Path(tempfile.mkdtemp(prefix="review-", dir=WORK))
    print(f"Build directory: {WORK}")
    volumes = ("NFX-Web",) if args.web_only else VOLUMES
    for name in (f"{v}.tex" for v in volumes):
        shutil.copyfile(HERE / name, WORK / name)
    shutil.copyfile(HERE / "nfxmanual.sty", WORK / "nfxmanual.sty")
    identity = [r"\renewcommand{\NFXrevision}{" + escape(revision()) + "}"]
    if (ROOT / ".git").exists() and shutil.which("git"):
        epoch = subprocess.check_output(
            ["git", "show", "-s", "--format=%ct", "HEAD"], cwd=ROOT, text=True).strip()
        # Repackaging the same measurements must not redate the manuals.
        os.environ["SOURCE_DATE_EPOCH"] = epoch
        os.environ["FORCE_SOURCE_DATE"] = "1"
        date = datetime.fromtimestamp(int(epoch), tz=timezone.utc).date()
        identity.append(r"\renewcommand{\today}{" + date.isoformat() + "}")
    if not args.web_only:
        identity.append(r"\renewcommand{\NFXproduct}{NFX " + escape(product_version()) + "}")
    save("nfxbuild.tex", identity)
    web = json.loads((ROOT / "web" / "package.json").read_text(encoding="utf-8"))
    save("nfxwebversion.tex", [r"\newcommand{\WebVersion}{" + escape(web["version"]) + "}"])
    if not args.web_only:
        catalog()
    if args.coverage:
        measurement()
        if args.source_coverage is not None:
            source_measurement(args.source_coverage)
    built = [build(engine, "MiKTeX" in version, name) for name in volumes]
    PDF.mkdir(parents=True, exist_ok=True)
    for file in built:
        os.replace(file, PDF / file.name)
    # Only remove this invocation's own intermediate files on success.
    shutil.rmtree(WORK)
    print(f"Technical manuals: {PDF}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, OverflowError, RuntimeError, ET.ParseError,
            subprocess.CalledProcessError) as exc:
        sys.exit(str(exc))
