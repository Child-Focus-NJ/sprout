[![CI](https://github.com/Child-Focus-NJ/sprout/actions/workflows/ci.yml/badge.svg)](https://github.com/Child-Focus-NJ/sprout/actions/workflows/ci.yml)
[![CodeQL](https://github.com/Child-Focus-NJ/sprout/actions/workflows/github-code-scanning/codeql/badge.svg)](https://github.com/Child-Focus-NJ/sprout/actions/workflows/github-code-scanning/codeql)
[![codecov](https://codecov.io/gh/Child-Focus-NJ/sprout/graph/badge.svg?token=026VQFDDLY)](https://codecov.io/gh/Child-Focus-NJ/sprout)

## Sprout – Volunteer Management System

**Sprout** is a Ruby on Rails application that replaces spreadsheet-based workflows with a centralized system for managing the full volunteer lifecycle.

Sprout supports the journey from initial inquiry through information session attendance, application eligibility, and ongoing follow-up — giving staff a clear view of every volunteer’s status in one place.

---

## Team

Working under **Dr. Peter DePasquale**

- **Spring 2026 Developers:** Isabelle Adams, Isabelle Larson, Wes Simpson, & Sufyan Waryah
- **Fall 2026 Developers:** Alisha Zaman, Will Roche, & Sufyan Waryah

---

## Core Capabilities

- **Volunteer funnel tracking:** Inquiry → info session registered → attended → application eligible → applied → inactive, with a status history timeline.
- **Public inquiry form:** Tablet- and mobile-friendly public form that creates/links volunteers and starts them in the funnel.
- **Admin dashboard:** Staff-facing views to search, filter, and sort volunteers by name, status, and referral source.
- **Information sessions & attendance:** Create sessions, register volunteers, and use an electronic sign-in sheet to record attendance and automatically advance statuses.
- **Notes & communication history:** Inline notes and system-generated entries (status changes, attendance) for a unified volunteer timeline.

---

## Tech Stack

- **Language:** Ruby 4.0.10
- **Framework:** Ruby on Rails 8.1.4.1
- **Database:** PostgreSQL
- **Cloud Services:** AWS
- **App Deployment:** Heroku
- **External APIs:** Mailchimp
- **Styling:** Tailwind CSS via `tailwindcss-rails`

Architecture, gem choices, and integration decisions are detailed in `docs/architecture-and-tech-stack.md` and `docs/feature-specifications.md`.

---

## Local Setup (Development)

Secrets live in `config/credentials.yml.enc`, unlocked by `config/master.key`. Do not put those values in a `.env` file.

Obtain the `master.key` file. Place the file in the `config/` directory before building the application.

### Option A: Docker (recommended)

**Prerequisites:** [Docker Desktop](https://docs.docker.com/get-docker/)

```sh
bin/dev-docker
```

This will:
- Build the Rails dev image
- Start PostgreSQL and run migrations automatically
- Start LocalStack and provision AWS resources used in local development (SQS queues, S3 bucket)
- Start the Rails server on http://localhost:3000

To rebuild after Gemfile or Dockerfile changes:
```sh
bin/dev-docker --build
```

To reset everything (database, LocalStack state):
```sh
bin/dev-docker --reset
```

**Styles missing after pulling a branch?** The container builds Tailwind CSS once at startup and doesn't watch for changes, so new classes won't show until you rebuild. With the containers running:
```sh
docker compose exec web bin/rails tailwindcss:build
```
Then refresh the page. To rebuild automatically while you work, keep this running in a second terminal instead:
```sh
docker compose exec web bin/rails "tailwindcss:watch[always]"
```

### Option B: Local Ruby (without AWS services)

1. **Install dependencies**
   ```sh
   bundle install
   ```

2. **Set up the database**
   ```sh
   bin/rails db:prepare
   ```
   
3. **Run the app**
   ```sh
   bin/dev
   ```
   This starts the Rails server along with a Tailwind CSS watcher and the background job worker. Running `bin/rails server` on its own skips the CSS build, so new styles won't show up.

Note: Local AWS stubs (SQS/S3 via LocalStack) are optional for most Rails work; Mailchimp email/SMS use Mandrill credentials when enabled.

For more implementation details, see [docs/](https://github.com/Child-Focus-NJ/sprout/tree/main/docs).

### App version

The page footer displays Sprout's version from the root `VERSION` file. Update this file when releasing a new version, then restart the app to load the change.

### Sign-in access

Sign-in is through Google. `db:seed` creates the default admin (`sprout@passaiccountycasa.org`) and the launch admins in every environment; admins add everyone else on the Employees tab of the Admin page.

The `ALLOW_ALL_DOMAINS` environment variable controls whether anyone else can get in:

- **Unset or `true` (default):** emails an admin has added can sign in, and so can any `@passaiccountycasa.org` Google account, which gets a regular user account the first time it signs in.
- **Any other value (e.g. `false`):** whitelist only. Only emails an admin has added can sign in, and no accounts are created automatically.

To try whitelist-only sign-in locally, add `ALLOW_ALL_DOMAINS=false` to your `.env`.
