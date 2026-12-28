class AlbumImage
  MAX_BYTES = 10.megabytes
  EXTENSIONS = { '.jpg' => 'JPEG', '.jpeg' => 'JPEG', '.png' => 'PNG', '.gif' => 'GIF' }.freeze
  FORMATS = {
    'JPEG' => ['image/jpeg', "\xFF\xD8\xFF".b],
    'PNG' => ['image/png', "\x89PNG\r\n\x1A\n".b],
    'GIF' => %w[image/gif GIF87a GIF89a],
    'BMP' => %w[image/bmp BM]
  }.freeze
  BOUNDS = { small: 200, medium: 500, large: 1200 }.freeze

  class Invalid < StandardError; end

  attr_reader :io, :filename, :content_type, :dimensions, :sha256

  def self.from_upload(upload)
    raise Invalid, 'Expected a file upload' unless upload.is_a?(ActionDispatch::Http::UploadedFile)

    filename = upload.original_filename
    expected_format = EXTENSIONS[File.extname(filename).downcase]
    raise Invalid, 'Unsupported filename extension' unless expected_format

    new(upload.tempfile, filename: filename, expected_format: expected_format)
  end

  def self.detect(io)
    io.rewind
    signature = io.read(8).to_s
    FORMATS.find { |_, (_, *signatures)| signature.start_with?(*signatures) }&.first
  ensure
    io.rewind
  end

  def self.decode(io, format, orient: false)
    # Decode every frame. Header-only probes can accept truncated JPEGs.
    operations = orient ? ['-auto-orient'] : []
    output, _, status = MiniMagick::Shell.new.execute(
      ['magick', '-regard-warnings', "#{format}:-", *operations, '-format', "%w %h\n", '-write', 'info:', 'null:'], stdin: io
    )
    match = /\A([1-9]\d*) ([1-9]\d*)\n/.match(output)
    raise 'ImageMagick (magick) is required to decode pictures' if status == 127

    match.captures.map(&:to_i) if status&.zero? && match
  rescue MiniMagick::TimeoutError
    nil
  ensure
    io.rewind
  end

  def self.transformations(size)
    bound = BOUNDS.fetch(size)
    # Rails loads page zero, and the MiniMagick processor auto-orients it before applying these operations.
    { format: :jpeg, background: 'white', alpha: 'remove', resize_to_limit: [bound, bound], colorspace: 'sRGB', strip: true, quality: 80 }
  end

  def initialize(io, filename:, expected_format: nil)
    @io = io.binmode
    @filename = filename
    raise Invalid, 'File must contain between 1 byte and 10 MiB' unless io.size.between?(1, MAX_BYTES)

    format = self.class.detect(io)
    raise Invalid, 'Unexpected image format' unless format && (expected_format.nil? || expected_format == format)

    @content_type = FORMATS.fetch(format).first
    @dimensions = self.class.decode(io, format, orient: true) || raise(Invalid, 'Image could not be decoded')
    digest = Digest::SHA256.new
    while (chunk = io.read(64.kilobytes))
      digest.update(chunk)
    end
    @sha256 = digest.hexdigest
    io.rewind
  end
end
