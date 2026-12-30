namespace :pictures do
  desc 'Verify every picture and its stored variants'
  task :verify_active_storage, [:deployment] => :environment do |_, args|
    verification = AlbumImageVerification.new(output: $stdout, environment: args.fetch(:deployment, Rails.env))
    result = Rails.logger.silence(Logger::UNKNOWN) { verification.call }
    abort 'Verification reports invalid pictures.' unless result
  end
end
