namespace :pictures do
  desc 'Inventory legacy photo rows and files without modifying them'
  task inventory_legacy: :environment do
    ActiveRecord::Base.logger.silence do
      LegacyPictureInventory.new(output: $stdout).call(
        environment: ENV.fetch('PICTURES_INVENTORY_ENVIRONMENT', Rails.env),
        image: ENV.fetch('PICTURES_INVENTORY_IMAGE', nil),
        image_tags: ENV.fetch('PICTURES_INVENTORY_IMAGE_TAGS', '').lines(chomp: true)
      )
    end
  end
end

namespace :pictures do
  desc 'Pause album photo writes and wait for in-flight writes to finish'
  task pause_writes: :environment do
    PhotoAlbumWrites.pause!
    puts 'Album photo writes are paused.'
  end

  desc 'Resume album photo writes'
  task resume_writes: :environment do
    PhotoAlbumWrites.resume!
    puts 'Album photo writes are enabled.'
  end

  desc 'Backfill legacy photos from a reviewed inventory on stdin'
  task migrate_to_active_storage: :environment do
    result = LegacyPictureBackfill.new(input: $stdin, output: $stdout, environment: ENV.fetch('PICTURES_INVENTORY_ENVIRONMENT', Rails.env)).call
    abort 'Backfill reports unresolved pictures.' unless result
  end

  desc 'Verify every picture and its stored variants against a manifest on stdin'
  task verify_active_storage: :environment do
    result = AlbumImageVerification.new(input: $stdin, output: $stdout, environment: ENV.fetch('PICTURES_INVENTORY_ENVIRONMENT', Rails.env)).call
    abort 'Verification reports invalid pictures.' unless result
  end
end
