# Heroku Manual Deployment Notes
This short guide assumes you have no prior application/database deployed and that you are doing this to deploy a working version on Heroku

1. Download and install the [Heroku CLI](https://devcenter.heroku.com/articles/heroku-cli)
2. Create a Heroku account, if you do not already have one.
3. From the `sprout` directory, issue the following commands in this order via the command line (shell):
   1. `heroku create <appname> --addons heroku-postgresql:essential-0` - creates the application, provisions the addon PostgreSQL database, and attaches it to the application. Additionally, this will:
      * set the application's `DATABASE_URL` environment variable to provide the database details to the application, and
      * add the `heroku` remote to your local git config file (`.git/config`) to enable git pushes directly to Heroku
   2. `git push heroku <branchname>:main` - pushes the named branch to Heroku's `main` branch.
>[!NOTE]
> When changing the URL of the app, set the redirect URL of the app in Google OAuth settings. See image below.
> <p align="center">
> <img width="304" height="381" alt="Screenshot 2026-11-12 at 9 17 54 PM" src="https://github.com/user-attachments/assets/3e129ae7-076c-40ce-b98e-364375d77370" />
> </p>

>[!NOTE]
> As part of the deployment process, the database migrations should execute via the [Procfile](../../Procfile). 

4. `heroku run "rake db:seed"` - seeds the database
5. `heroku config:set RAILS_MASTER_KEY="$(cat config/master.key)"` - passes the value of the encryption master key to the application, so that keys used for external services (Mailchimp,
Mandrill, Google OAuth) work correctly. This will restart the application to apply the variables.

## Reporting date ranges

Reports use the current date when End Date is omitted.

The maximum report lookback can be configured after CASA approves
a retention period:

```bash
heroku config:set SPROUT_REPORT_MAX_LOOKBACK_YEARS=10 -a <appname>
```

The value above is an example, not an approved limit.
The setting must be a positive integer.

Until this setting is configured, no maximum lookback policy is imposed.

Information session sign-ups count existing registration records
by scheduled session date. Applications are counted by submission date.
Both include the entire final day of the requested date range.

## SMS and email delivery

SMS and email sending are enabled by default in the Rails production
environment. Development and test environments remain disabled by default.

Explicit environment variables override these defaults:

- `SPROUT_SMS_MAILCHIMP_ENABLED`
- `SPROUT_EMAIL_MAILCHIMP_ENABLED`

Heroku QA deployments also use the Rails production environment.
Disable both integrations in QA unless live messaging has been approved
and the environment contains only appropriate testing contacts.

```bash
heroku config:set SPROUT_SMS_MAILCHIMP_ENABLED=false SPROUT_EMAIL_MAILCHIMP_ENABLED=false -a <appname>
```

Live delivery requires valid Mailchimp Transactional credentials,
an approved SMS sender, and an authenticated email sending domain.


### Template emails and follow-up reminders

Bulk template emails and automated follow-up reminders use the Mailchimp
Transactional API and the same encrypted Mandrill credentials as individual
emails. A separate SMTP API key is not required for these delivery paths.

Setting `SPROUT_EMAIL_MAILCHIMP_ENABLED=false` pauses follow-up reminder
scheduling and prevents already queued reminder jobs from sending emails.
Pending reminders can resume when email sending is enabled again.

Provider-accepted reminders are no longer eligible for another send.
The associated Communication remains queued until Mailchimp confirms sending.
