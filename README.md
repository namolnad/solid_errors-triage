# solid_errors_triage

Notification triage and retention for [Solid Errors](https://github.com/fractaledmind/solid_errors).

Solid Errors emails on every occurrence out of the box. For anything recurring
that trains you to filter the alerts — and a filtered alert is the same as no
alert. This fires on the transitions that carry information instead.

## Install

```ruby
gem "solid_errors_triage"
```

Adding the gem is the whole setup. Defaults are the rules below; override them in
`config/solid_errors.yml` (copy `config/solid_errors.example.yml` from this repo)
or in an initializer.

## What it changes

**Notification triggers.** The gem switches off Solid Errors'
`email_every_occurrence` (unless the app sets it), which leaves Solid Errors
emailing an error's first occurrence and the occurrence that reopens it. On top of
that, from the `occurrence_created.solid_errors` and `error_resolved.solid_errors`
events, it emails on occurrence milestones (10th, 100th, 1000th — roughly
logarithmic, because the 2nd occurrence tells you nothing the 1st didn't but the
100th says this is systemic), on a rate spike, and on resolve. A milestone is
counted up to the occurrence in hand, so two committed together cannot both skip
it. A rate spike emails once per error per quiet period (an hour by default),
however long it lasts, so a loop erroring 10,000 times sends one email. The quiet
period is kept in `Rails.cache`, or in the process when the cache is a `NullStore`.

Nothing in Solid Errors is patched. The extra emails go through Solid Errors' own
mailer with a reason, and the gem sets Solid Errors' `email_subject` (unless the
app sets one) so every subject says which rule fired: `(reopened)`,
`(10th occurrence)`, `(rate spike)`, `✅ RESOLVED:`. Requires Solid Errors 0.10.

**Retention.** `SolidErrorsTriage::CleanupJob` prunes old *resolved* errors
nightly. Unresolved ones are never deleted at any age — an error nobody has looked
at is not an error nobody needs, and dropping it would make the errors page lie
about what is outstanding. Set the retention here rather than with Solid Errors'
own `destroy_after`, which prunes inline and so lands a multi-table delete inside
the request that just errored.

```yaml
# config/solid_errors.yml
destroy_resolved_after_days: 90
```

```yaml
# config/recurring.yml
cleanup_solid_errors:
  class: SolidErrorsTriage::CleanupJob
  schedule: every day at 2am
```

**Development.** Local exceptions are a firehose — every typo in a view — and
persisting them makes the errors page useless for the thing it's for. Solid Errors
can now be switched off per environment:

```ruby
# config/environments/development.rb
config.solid_errors.enabled = false
```

## Upgrading from 0.3

Solid Errors 0.10 does two things this gem used to, so 0.4 drops them. Where
an old setting would now be lost, boot fails with a
`SolidErrorsTriage::Configuration::RemovedOption` naming the replacement.

1. **Require Solid Errors 0.10.** `bundle update solid_errors solid_errors_triage`.

2. **Job arguments and request params.** Solid Errors 0.10 records neither
   unless `config.solid_errors.record_arguments` / `record_params` is true, and
   both are false by default. So `withhold_job_arguments: true` and
   `withhold_request_params: true` (in `config/solid_errors.yml` or the
   initializer) are already what happens: they are ignored with a deprecation
   warning, and can be deleted. Set to `false`, they meant "record these", which
   now takes `record_arguments` / `record_params`, so they raise. Left blank,
   they are ignored. The `withhold_*` readers are gone, so code or specs that
   read `SolidErrorsTriage.config.withhold_*` should read
   `SolidErrors.record_arguments` / `SolidErrors.record_params` instead.

3. **Normalizers.** Move each `config.normalize(...)` into
   `config.solid_errors.fingerprint`, in `config/application.rb`. Before:

   ```ruby
   # config/initializers/solid_errors_triage.rb
   SolidErrorsTriage.configure do |config|
     config.normalize(lambda { |error|
       next nil unless defined?(Anthropic::Errors::APIError)
       next nil unless error.is_a?(Anthropic::Errors::APIError)

       id = error.message[/\breq_[A-Za-z0-9]+/]
       next nil if id.nil?

       [ error.message.gsub(id, "req_[NORMALIZED]"), { anthropic_request_id: id } ]
     })
   end
   ```

   After:

   ```ruby
   # config/application.rb
   config.solid_errors.fingerprint = ->(error:, attributes:) {
     message = attributes[:message]
     if defined?(Anthropic::Errors::APIError) && error.is_a?(Anthropic::Errors::APIError)
       message = message.gsub(/\breq_[A-Za-z0-9]+/, "req_[NORMALIZED]")
     end
     [ attributes[:exception_class], message, attributes[:severity], attributes[:source] ].join
   }
   ```

   The fingerprint changes only how occurrences are grouped. The id needs no
   copy into the context any more: every occurrence keeps the message as raised
   in `context["message"]`, so the id is still there to quote in a support
   ticket.

   Existing errors keep grouping as long as the fingerprint builds the same
   string the normalizer did. Solid Errors hashes the exception class, message,
   severity and source joined together, and the example above joins those same
   four with the message rewritten as before. A fingerprint that builds anything
   else regroups once: an error recorded before the change no longer matches, so
   its next occurrence starts a new error. Resolve the old ones once the new ones
   appear.

## Configuration reference

```ruby
SolidErrorsTriage.configure do |config|
  config.counts = [ 10, 100, 1_000 ]
  config.rate_threshold = { count: 30, window: 300, quiet: 3_600 }  # seconds
  config.notify_on_resolved = true
  config.destroy_after = 90.days                      # read by CleanupJob
end
```

Configuration Solid Errors itself reads earlier — `connects_to`,
`base_controller_class`, `enabled`, `email_every_occurrence`, `fingerprint`,
`record_params`, `record_arguments` — still belongs in `config/application.rb`, because the
engine reads it from its own initializer, which runs before `config/initializers/*`.

## A consequence worth knowing

Error mail is sent with `deliver_later`, so reporting an error never blocks on
SMTP. That means error mail rides the queue: an outage that takes the queue down
also takes down the emails telling you about it. The errors are still recorded —
the `/errors` page reads the database directly — they just won't arrive by mail.

## Tests

```bash
bundle exec rake test
```

The decision logic is a plain object taking counts rather than records, so the
rules are tested exhaustively without a database or the engine loaded.
