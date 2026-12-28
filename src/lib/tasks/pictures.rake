namespace :pictures do
  desc 'Verify every picture and its stored variants against a manifest on stdin'
  task verify_active_storage: :environment do
    result = AlbumImageVerification.new(input: $stdin, output: $stdout, environment: ENV.fetch('PICTURES_INVENTORY_ENVIRONMENT', Rails.env)).call
    abort 'Verification reports invalid pictures.' unless result
  end
end
