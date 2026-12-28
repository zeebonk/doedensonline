class AlbumImageCleanup
  def self.purge(key)
    blob = ActiveStorage::Blob.find_by(key: key)
    return unless blob

    objects = blob.with_lock do
      unless blob.attachments.exists?
        variants = blob.variant_records.includes(image_attachment: :blob).to_a
        derivatives = variants.filter_map(&:image_blob).uniq.sort_by(&:id)
        variants.each do |variant|
          variant.image.detach
          variant.destroy!
        end
        removable = derivatives.select do |derivative|
          derivative.with_lock do
            derivative.destroy! unless derivative.attachments.exists?
          end
        end
        blob.destroy!
        removable << blob
      end
    end
    return unless objects

    source = objects.pop
    results = objects.map { |object| delete_object(object) }
    if results.all?
      delete_object(source)
    else
      Rails.logger.error("Album image source retained after variant deletion failure for blob #{source.id} (#{source.service_name}/#{source.key})")
    end
  rescue ActiveRecord::RecordNotFound
    # A concurrent cleanup already claimed this blob.
  rescue StandardError => e
    Rails.logger.error("Album image cleanup failed for #{key}: #{e.class}")
  end

  def self.delete_object(blob)
    blob.service.delete(blob.key)
    true
  rescue StandardError => e
    Rails.logger.error("Album image deletion failed for blob #{blob.id} (#{blob.service_name}/#{blob.key}): #{e.class}")
    false
  end
  private_class_method :delete_object
end
