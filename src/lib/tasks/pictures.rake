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
