class AlbumImageStaging
  def self.with_batch
    batch = new
    committed = yield batch
  ensure
    batch.discard unless committed
  end

  def initialize
    @keys = []
  end

  def prepare(source, metadata: {})
    width, height = source.dimensions
    details = metadata.merge(width: width, height: height, sha256: source.sha256, analyzed: true)
    blob = upload(source.io, source.filename, source.content_type, details)

    AlbumImage::BOUNDS.each_key do |size|
      variation = blob.variant(AlbumImage.transformations(size)).variation
      source.io.rewind
      variation.transform(source.io) do |output|
        derivative = upload(output, "#{size}.jpg", 'image/jpeg', analyzed: true)
        blob.variant_records.create!(variation_digest: variation.digest, image: derivative)
      end
    end

    blob
  end

  def discard
    # The source owns its attached variants. Keys for incomplete variants may still be unreferenced.
    @keys.each { |key| AlbumImageCleanup.purge(key) }
  end

  private

  def upload(io, filename, content_type, metadata)
    key = ActiveStorage::Blob.generate_unique_secure_token
    @keys << key
    io.rewind
    ActiveStorage::Blob.create_and_upload!(key: key, io: io, filename: filename, content_type: content_type, metadata: metadata, identify: false)
  end
end
