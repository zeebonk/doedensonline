class AlbumImageVerification
  class Invalid < StandardError; end

  def initialize(output:, environment:)
    @output = output
    @environment = environment
    @service = ActiveStorage::Blob.service.name.to_s
  end

  def call
    checked = 0
    errors = 0
    PhotoAlbumPicture.find_each(batch_size: 100) do |picture|
      checked += 1
      verify(picture)
    rescue Invalid, AlbumImage::Invalid => e
      errors += 1
      @output.puts(JSON.generate(type: 'error', id: picture.id, message: e.message))
    rescue StandardError => e
      errors += 1
      @output.puts(JSON.generate(type: 'error', id: picture.id, message: e.class.name))
    end
    @output.puts(JSON.generate(type: 'summary', environment: @environment, service: @service, checked: checked, errors: errors))
    errors.zero?
  end

  private

  def verify(picture)
    attachments = ActiveStorage::Attachment.where(record: picture, name: 'image').includes(:blob).to_a
    raise Invalid, 'Expected exactly one image attachment' unless attachments.one?

    attachment = attachments.first
    blob = attachment.blob
    raise Invalid, 'Image uses the wrong storage service' unless blob.service_name == @service

    dimensions = blob.open do |file|
      source = AlbumImage.new(file, filename: blob.filename.to_s)
      unless source.sha256 == blob.metadata['sha256'] && source.content_type == blob.content_type && source.dimensions == blob.metadata.values_at('width', 'height')
        raise Invalid, 'Source checksum, format or dimensions differ from metadata'
      end

      source.dimensions
    end

    AlbumImage::BOUNDS.each do |size, bound|
      derivative = attachment.variant(size).image&.blob
      raise Invalid, "Missing tracked #{size} JPEG" unless derivative&.content_type == 'image/jpeg' && derivative.service_name == @service

      derivative.open do |file|
        actual = AlbumImage.decode(file, 'JPEG') if AlbumImage.detect(file) == 'JPEG'
        raise Invalid, "Invalid #{size} JPEG dimensions" unless valid_dimensions?(actual, dimensions, bound)
      end
    end
  end

  def valid_dimensions?(actual, original, bound)
    return false unless actual
    return actual == original if original.max <= bound

    scale = Rational(bound, original.max)
    actual.max == bound && actual.zip(original).all? do |pixels, source_pixels|
      expected = [1, source_pixels * scale].max
      pixels.between?(expected.floor, expected.ceil)
    end
  end
end
