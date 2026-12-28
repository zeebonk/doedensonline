class LegacyPictureFiles
  SIZES = %w[large medium small].freeze

  def self.filename_issue(filename)
    return 'blank' if filename.blank?
    return 'unsafe' if !filename.valid_encoding? || filename.bytesize > 255 || filename.in?(%w[. .. .keep]) || filename.match?(%r{[/\\\p{Cntrl}]})

    nil
  end

  def self.open(path, &block)
    File.open(path, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
      raise IOError, 'Expected a regular legacy file' unless file.stat.file?

      file.binmode
      block.call(file)
    end
  end

  def self.delete_unshared(picture_id, filename)
    return if filename_issue(filename) || PhotoAlbumPicture.exists?(filename: filename)

    SIZES.each do |size|
      directory = Rails.public_path.join('images', size)
      path = directory.join(filename)
      next unless directory.realpath == directory && path.lstat.file?

      path.unlink
    rescue Errno::ENOENT
      next
    rescue SystemCallError => e
      Rails.logger.error("Legacy image deletion failed for picture #{picture_id} (#{size}): #{e.class}")
    end
  end
end
