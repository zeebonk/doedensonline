# DoedensOnline

DoedensOnline is the website of the Doedens family, at
[doedensonline.nl](https://doedensonline.nl). Family members sign in to
share news and photo albums and to comment on them. The site is in Dutch.

The site is a Rails app in `src/`. OpenTofu in `iac/` sets up the server and
deploys the app. GitHub Actions tests every change, deploys every push to
`master` to [dev.doedensonline.nl](https://dev.doedensonline.nl) and every
GitHub Release to production.


## Run locally

You need Docker and [mise](https://mise.jdx.dev). From the repo root:

```
mise trust
mise install
mise run app:serve
```

This starts the Rails app and a local PostgreSQL 18 container. PostgreSQL data
is kept in Docker's `postgresql-data` volume.

Open http://127.0.0.1:8080 and sign in as `Gijs` with the password
`password`.


## Everything else

Tests, linting, releases, deploys and the infrastructure all run as mise
tasks, locally and in CI. To list them:

```
mise tasks
```

`mise run <task> --help` shows the arguments of a task.

See the [Solid Queue runbook](docs/runbooks/solid-queue.md) for worker checks
and job recovery.

Run `mise run pictures:verify_active_storage local` to check stored photo
originals and their JPEG variants. For a hosted environment, pass `dev` or
`prod` and `--ssh-host <host>`. The read-only check emits JSON Lines and exits
nonzero if it finds an error. Keep any saved report private.

A rollback to legacy photo storage also requires the archived photo files and
the legacy mounts. See the [storage cutover runbook at the migration revision](https://github.com/zeebonk/doedensonline/blob/e0a9b0995345b044e1e14ad6e83b7a30ad2cc665/docs/runbooks/retire-legacy-photo-storage.md#deploy-and-verify)
for the recovery sequence.
