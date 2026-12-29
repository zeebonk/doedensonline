# Solid Queue

Puma starts a Solid Queue supervisor in development and production. It forks one
worker with two job threads, one dispatcher for due scheduled jobs, and a
scheduler for finished-job retention. Compose starts the same processes with
`mise run app:serve`. Migrations, seeds, runners, and asset builds boot without
starting the supervisor. Rails tests use the Active Job test adapter.

Queue records live in the app's primary PostgreSQL database and are included in
its backups. The deployment migration creates the queue tables before Puma
starts. The web and queue processes have independent connection pools. Each
pool defaults to five connections, with room for two job threads plus polling
and heartbeat connections even when `RAILS_MAX_THREADS` is below four.

## Check the queue

Open a Rails console in the serving container. Locally, use
`docker compose exec app bin/rails console`. On the Docker host, use
`docker exec -it doedensonline-dev bin/rails console` (use
`doedensonline-prod` for production).

```ruby
SolidQueue::Process.order(:kind).pluck(:kind, :pid, :last_heartbeat_at)
SolidQueue::ReadyExecution.group(:queue_name).count
SolidQueue::ReadyExecution.group(:queue_name).minimum(:created_at)
SolidQueue::ScheduledExecution.where(scheduled_at: ..Time.current).minimum(:scheduled_at)
SolidQueue::ClaimedExecution.count
SolidQueue::FailedExecution.count
```

Expect a worker, dispatcher, scheduler and supervisor with current heartbeats.
The default heartbeat interval is one minute and processes become stale after
five minutes. Compare the oldest ready timestamp per queue with the current
time to measure backlog age. Check the oldest overdue scheduled job to see
whether the dispatcher is keeping up. If heartbeats stall or backlog age keeps
growing, check container logs for process exits and database errors.

## Inspect and recover a failure

List the most recent failures and select one by its database ID.

```ruby
SolidQueue::FailedExecution.order(id: :desc).limit(20).pluck(:id, :job_id, :created_at)
failure = SolidQueue::FailedExecution.find(123) # Replace with the failure ID.
[failure.job.class_name, failure.job.active_job_id, failure.exception_class, failure.message]
```

Inspect the job inputs and backtrace in the console as needed. Keep job
arguments and error details out of shared logs and tickets. After resolving the
cause and checking whether the previous attempt performed any external side
effects, use `failure.retry` to queue a fresh attempt. Use `failure.discard`
only when the job can be dropped.

On a normal Docker stop, Puma stops the supervisor, which gives running jobs
up to five seconds to finish. An abruptly killed worker can leave an interrupted
job in failed executions with `ProcessExitError`, or with `ProcessPrunedError`
after a stale registration is pruned. Review those failures before retrying.
Committed ready and scheduled jobs remain in PostgreSQL across container
replacement.

The scheduler enqueues finished-job cleanup hourly, at minute 12. The cleanup
removes finished jobs older than one day. Pending and failed jobs remain
available for processing or operator review.

## Rollout checks

On dev, check the migration on a fresh PostgreSQL database and a copy of the
previous schema. Verify that only the serving container registers processes.
In a Rails console, enqueue a harmless scheduled job and record its ID.

```ruby
probe = SolidQueue::RecurringJob.set(wait: 1.minute).perform_later('Rails.logger.info("Solid Queue rollout probe")')
probe.job_id
```

Replace the serving container while the job is scheduled. Confirm that the
replacement emits the probe line and that the job has a `finished_at` timestamp
in `SolidQueue::Job.find_by!(active_job_id: probe.job_id)`. Repeat with a probe
enqueued inside an `ApplicationRecord.transaction` that raises
`ActiveRecord::Rollback`, and confirm no row survives. Also verify in dev that
an interrupted in-flight probe appears in failures and can be retried after
the worker restarts. On prod, check migration success, `/up`, and process
heartbeats after release.

For an image rollback, leave the additive queue tables in place. Stop workers
before restoring a database backup and review queued operations before
resuming processing.

## Subscriber notifications

News and album publication enqueue a `NewsSubscriberNotificationJob` or
`PhotoAlbumSubscriberNotificationJob` per eligible subscriber on the
`notifications` queue. Job logs include the Active Job ID, publication type
and ID, and recipient ID. The worker checks the current subscription and
email address at delivery time. SMTP connection and read timeouts are five
seconds each. Transient SMTP failures can retry four times with increasing
delays. Permanent failures and exhausted retries appear in failed executions.
Check delivery logs before retrying a failed job because SMTP may have
accepted the message on an earlier attempt.

On dev, publish a news item and an album with controlled recipients. Confirm
that both requests return before delivery, the intended recipients receive
mail, and the queue drains. In production, check the queue and delivery logs
for the first normal news and album publications. Use the production
subscriber list only for real publications.

Before rolling back to the image that sends notifications during the request,
pause publishing and let the current worker drain notifications. Review
scheduled and failed notifications before changing images.
