max_threads = Integer(ENV.fetch('RAILS_MAX_THREADS', 5))
threads max_threads, max_threads

bind "tcp://0.0.0.0:#{ENV.fetch('PORT', 8080)}"
rails_environment = ENV.fetch('RAILS_ENV', 'development')
environment rails_environment

plugin :solid_queue if %w[development production].include?(rails_environment)
