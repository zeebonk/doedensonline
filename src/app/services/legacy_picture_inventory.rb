require 'digest'
require 'json'
require 'open3'

class LegacyPictureInventory
  SIZES = %w[large medium small].freeze
  SIGNATURES = {
    'JPEG' => ["\xFF\xD8\xFF".b],
    'PNG' => ["\x89PNG\r\n\x1A\n".b],
    'GIF' => %w[GIF87a GIF89a],
    # The legacy uploader saves BMP thumbnails with .jpg filenames.
    'BMP' => ['BM']
  }.freeze
  MAGICK_LIMITS = %w[
    -limit thread 1 -limit memory 64MiB -limit map 128MiB -limit disk 256MiB -limit time 15 -limit list-length 256
  ].freeze

  def initialize(output:, root: Rails.public_path.join('images'))
    @output = output
    @root = Pathname(root).expand_path
  end

  def call(environment:, image:, image_tags: [])
    validate_directories!
    rows = PhotoAlbumPicture.order(:id).pluck(:id, :photo_album_id, :filename)
    references = rows.filter_map { |_, _, filename| filename if filename_issue(filename).nil? }.tally
    shared_sources = {}
    actions = Hash.new(0)

    write(type: 'inventory', environment: environment, image: image, image_tags: image_tags, rails_env: Rails.env, started_at: Time.now.utc.iso8601)
    rows.each do |id, album_id, filename|
      issue = filename_issue(filename)
      record = { type: 'picture', id: id, album_id: album_id, filename: filename }
      if issue
        record[:filename_issue] = issue
      elsif references.fetch(filename) > 1
        record[:filename_issue] = 'shared'
        record[:sources] = shared_sources[filename] ||= sources_for(filename)
      else
        record[:sources] = sources_for(filename)
        record[:best_live_source] = SIZES.find { |size| record[:sources].fetch(size).fetch(:status) == 'valid' }
      end
      record[:action] = action_for(record[:filename_issue], record[:best_live_source])
      actions[record[:action]] += 1
      write(record)
    end

    unreferenced_count = report_unreferenced(references)
    write(type: 'summary', pictures: rows.size, actions: actions, unreferenced_entries: unreferenced_count, finished_at: Time.now.utc.iso8601)
  end

  private

  def validate_directories!
    SIZES.each do |size|
      directory = @root.join(size)
      next if directory.directory? && directory.realpath == directory

      raise "Legacy image directory is missing or resolves through a symlink: #{directory}"
    end
  end

  def filename_issue(filename)
    return 'blank' if filename.blank?
    return 'unsafe' if filename.bytesize > 255 || filename.in?(%w[. .. .keep]) || filename.match?(%r{[/\\\p{Cntrl}]})

    nil
  end

  def sources_for(filename)
    SIZES.index_with { |size| inspect_file(@root.join(size, filename)) }
  end

  def action_for(issue, best_source)
    return 'manual_review' if issue

    case best_source
    when 'large' then 'regenerate_from_large'
    when 'medium' then 'seek_large_backup_or_use_degraded_medium'
    when 'small' then 'seek_large_backup_or_approve_degraded_small'
    else 'seek_large_backup_or_resolve_manually'
    end
  end

  def report_unreferenced(references)
    count = 0
    SIZES.each do |size|
      directory = @root.join(size)
      Dir.each_child(directory, encoding: Encoding::UTF_8) do |filename|
        next if filename == '.keep' || references.key?(filename)

        record = { type: 'unreferenced', size: size, filename: filename.scrub }
        record[:filename_base64] = [filename].pack('m0') unless filename.valid_encoding?
        record[:source] = inspect_file(File.join(directory.to_s.b, filename.b))
        write(record)
        count += 1
      end
    end
    count
  end

  def inspect_file(path)
    return { status: 'unsafe' } unless File.lstat(path).file?

    File.open(path, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
      file.binmode
      before = file.stat
      return { status: 'unsafe' } unless before.file?

      signature = file.read(8).to_s
      format = SIGNATURES.keys.find { |name| signature.start_with?(*SIGNATURES.fetch(name)) }
      file.rewind
      dimensions = decode(file, format) if format
      file.rewind
      digest = Digest::SHA256.new
      while (chunk = file.read(64 * 1024))
        digest.update(chunk)
      end

      after = file.stat
      return { status: 'changed_during_scan' } if [before.size, before.mtime, before.ctime] != [after.size, after.mtime, after.ctime]

      details = { bytes: before.size, sha256: digest.hexdigest, format: format }
      return details.merge(status: 'corrupt') unless dimensions

      details.merge(status: 'valid', width: dimensions.first, height: dimensions.last)
    end
  rescue Errno::ENOENT
    { status: 'missing' }
  rescue Errno::ELOOP
    { status: 'unsafe' }
  rescue Errno::EACCES, Errno::EPERM, Errno::EIO
    { status: 'unreadable' }
  end

  def decode(file, format)
    # Read pixel data for every frame. Header-only probes can accept truncated JPEGs.
    output, _, status = Open3.capture3(
      'magick', *MAGICK_LIMITS, '-regard-warnings', "#{format}:-", '-format', "%w %h\n", '-write', 'info:', 'null:',
      stdin_data: file, binmode: true
    )
    match = /\A([1-9]\d*) ([1-9]\d*)\n/.match(output)
    match.captures.map(&:to_i) if status.success? && match
  rescue Errno::ENOENT
    raise 'ImageMagick (magick) is required to decode legacy pictures'
  end

  def write(record)
    @output.puts(JSON.generate(record))
  end
end
