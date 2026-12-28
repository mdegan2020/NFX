function plan = buildfile()
    %buildfile - Check NFX sources, run MATLAB tests or package a qualified build
    %   buildtool             Check MATLAB sources and completion metadata.
    %   buildtool test        Run the default MATLAB regression selection.
    %   buildtool gateways    Compile and fingerprint the two Windows binaries.
    %   buildtool package     Assemble distributions from a clean, tested checkout.
    %   buildtool verify      Compare the release directory with its inputs.
    %
    %   See release/README.md for the separate full qualification commands.
    plan = buildplan(localfunctions);
    plan("check") = matlab.buildtool.tasks.CodeIssuesTask("src", ...
        WarningThreshold=0, Results="artifacts/release/code-issues.sarif");
    plan("signatures").Dependencies = "check";
    plan("test").Dependencies = "signatures";
    plan("package").Dependencies = "signatures";
    plan("verify").Dependencies = "signatures";
    plan.DefaultTasks = "signatures";
end

function signaturesTask(context)
    % Validate MATLAB's own schema before running or packaging the library.
    file = fullfile(context.Plan.RootFolder, "src", ...
        "resources", "functionSignatures.json");
    old = path;
    restore = onCleanup(@() path(old));
    addpath(fullfile(context.Plan.RootFolder, "src"));
    issues = validateFunctionSignaturesJSON(file);
    context.assertTrue(isempty(issues), evalc('disp(issues)'));
end

function testTask(~)
    % Preserve the normal NFX test selection and optional dependency rules.
    runTests();
end

function gatewaysTask(context)
    % Build the pinned codec libraries and adapters before accelerated tests.
    distribution(context, " --gateways");
end

function packageTask(context)
    % Never rebuild a tested MEX here. A new binary needs a new qualification.
    distribution(context, "");
end

function verifyTask(context)
    % Rebuild the measured manuals and check the existing distribution.
    distribution(context, " --verify");
end

function distribution(context, flag)
    previous = cd(context.Plan.RootFolder);
    restore = onCleanup(@() cd(previous));
    exe = fullfile(matlabroot, "bin", "matlab.exe");
    command = "python -B release/build_release.py --matlab """ + exe + """" + flag;
    [status, log] = system(command, '-echo');
    context.assertTrue(status == 0, log);
end
