#pragma once

#include "nfx/reader.hpp"

#include <algorithm>
#include <atomic>
#include <exception>
#include <thread>
#include <vector>

namespace nfx::detail {

inline std::size_t thread_budget(std::size_t requested) {
    if (!requested) throw Error(ErrorCode::invalid, "Threads must be positive.");
    const auto hardware = std::thread::hardware_concurrency();
    return std::min<std::size_t>(requested, hardware ? hardware : 1);
}

// Run independent jobs with disjoint outputs. The caller is worker zero.
// All threads join, including on a failure to start another worker. Report
// the earliest failed job in input order, regardless of completion order.
template <class Job>
void parallel_for_indexed(std::size_t jobs, std::size_t requested, Job job) {
    const auto count = std::min(jobs, thread_budget(requested));
    if (count <= 1) {
        for (std::size_t i = 0; i < jobs; ++i) job(i, 0);
        return;
    }
    std::atomic<std::size_t> next{0};
    std::atomic<bool> failed{false};
    struct Failure {
        std::size_t index;
        std::exception_ptr error;
    };
    std::vector<Failure> failures(count, Failure{jobs, {}});
    const auto work = [&](std::size_t worker) noexcept {
        while (!failed.load(std::memory_order_relaxed)) {
            const auto i = next.fetch_add(1, std::memory_order_relaxed);
            if (i >= jobs) return;
            try {
                job(i, worker);
            } catch (...) {
                failures[worker] = {i, std::current_exception()};
                failed.store(true, std::memory_order_relaxed);
                return;
            }
        }
    };
    std::vector<std::thread> pool;
    pool.reserve(count - 1);
    try {
        for (std::size_t i = 1; i < count; ++i) pool.emplace_back(work, i);
    } catch (...) {
        failed.store(true, std::memory_order_relaxed);
        for (auto& thread : pool) thread.join();
        throw Error(ErrorCode::limit, "Could not start a native decoder thread.");
    }
    work(0);
    for (auto& thread : pool) thread.join();
    const auto first = std::min_element(failures.begin(), failures.end(),
        [](const auto& a, const auto& b) { return a.index < b.index; });
    if (first->error) std::rethrow_exception(first->error);
}

template <class Job>
void parallel_for(std::size_t jobs, std::size_t requested, Job job) {
    parallel_for_indexed(jobs, requested, [&](std::size_t i, std::size_t) { job(i); });
}

} // namespace nfx::detail
