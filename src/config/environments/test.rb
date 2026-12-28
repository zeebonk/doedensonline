DoedensOnline::Application.configure do
  config.active_job.queue_adapter = :test

  config.cache_classes = true

  config.eager_load = false

  config.i18n.raise_on_missing_translations = true

  config.public_file_server.enabled = true
  config.public_file_server.headers = { 'Cache-Control' => 'public, max-age=3600' }

  config.consider_all_requests_local       = true
  config.action_controller.perform_caching = false

  config.action_dispatch.show_exceptions = :rescuable

  config.action_controller.allow_forgery_protection = false
  config.action_controller.raise_on_missing_callback_actions = true

  config.action_mailer.delivery_method = :test

  config.active_support.deprecation = :stderr
  config.active_support.test_order = :random

  config.log_level = ENV.fetch('RAILS_LOG_LEVEL', 'fatal')
end
