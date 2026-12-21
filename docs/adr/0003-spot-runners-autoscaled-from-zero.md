# ADR 0003: Spot runners pool, autoscaled from 0

> Français : [0003-spot-runners-autoscaled-from-zero.fr.md](0003-spot-runners-autoscaled-from-zero.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-21

## Context

CI load comes in bursts and is zero most of the time. Runner nodes must not cost anything when no job runs, and a burst must not burn the credits.

## Options considered

1. **GitHub-hosted runners only**: no infrastructure, but the subject asks for self-hosted runners.
2. **Fixed on-demand pool**: always ready, pays 24/7.
3. **On-demand pool autoscaled 0..N**: no idle cost, full price when used.
4. **Spot pool autoscaled 0..N**: no idle cost, much cheaper when used, nodes can be preempted.

## Decision

Pool `runners`: `e2-standard-2`, `spot = true`, autoscaling `min_node_count = 0`, `max_node_count = 3`, taint `workload=runners:NoSchedule`. Scale set: `minRunners = 0`, `maxRunners = 6`, runner requests `800m` CPU / `2Gi`, so 2 runners per node and a 3rd Pending runner triggers a new node. Cluster profile `OPTIMIZE_UTILIZATION` to remove idle nodes faster.

## Consequences

- **+** Zero runner cost when no job runs.
- **+** Hard cap: at most 3 nodes and 6 parallel jobs, which protects the credits.
- **−** The first job after a quiet period waits for a node to be created.
- **−** A Spot node can be preempted during a job: the job must be re-run.
- **−** Beyond 6 parallel jobs, jobs wait in the queue.
