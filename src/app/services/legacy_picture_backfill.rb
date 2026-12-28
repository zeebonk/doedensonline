class LegacyPictureBackfill
  class Unresolved < StandardError; end

  def initialize(input:, output:, environment:, root: Rails.public_path.join('images'), recovery: Rails.root.join('tmp/photo-album-recovery'))
    @output = output
    @environment = environment
    @root = Pathname(root).expand_path
    @recovery = Pathname(recovery).expand_path
    records = input.each_line.map { |line| JSON.parse(line) }
    header = records.find { |record| record['type'] == 'inventory' }
    raise Unresolved, 'Expected a fresh inventory from this environment' unless header&.fetch('environment') == environment

    @inventory = index(records, 'picture')
    @reviews = index(records, 'review')
    summary = records.find { |record| record['type'] == 'summary' }
    raise Unresolved, 'Inventory is incomplete' unless summary&.fetch('pictures') == @inventory.size
  end

  def call
    counts = Hash.new(0)
    PhotoAlbumWrites.with_maintenance do
      write(type: 'manifest', environment: @environment, service: ActiveStorage::Blob.service.name)
      PhotoAlbumPicture.includes(image_attachment: :blob).find_each(batch_size: 100) do |picture|
        already_attached = picture.image.attached?
        blob = already_attached ? picture.image.blob : migrate(picture)
        write(manifest_entry(picture, blob)) if blob.metadata['legacy']
        counts[already_attached ? :skipped : :migrated] += 1
      rescue Unresolved, AlbumImage::Invalid => e
        write(type: 'error', id: picture.id, message: e.message)
        counts[:errors] += 1
      rescue StandardError => e
        write(type: 'error', id: picture.id, message: e.class.name)
        counts[:errors] += 1
      end
      write(type: 'summary', **counts)
    end
    counts[:errors].zero?
  end

  private

  def index(records, type)
    records.select { |record| record['type'] == type }.each_with_object({}) do |record, indexed|
      id = Integer(record.fetch('id'))
      raise Unresolved, "Duplicate #{type} record for picture #{id}" if indexed.key?(id)

      indexed[id] = record
    end
  end

  def migrate(picture)
    inventory = @inventory[picture.id]
    matches = inventory && inventory.values_at('album_id', 'filename') == [picture.photo_album_id, picture.filename]
    raise Unresolved, 'Picture changed since inventory' unless matches

    raise Unresolved, 'Unsafe or blank legacy filename' if LegacyPictureFiles.filename_issue(picture.filename)

    provenance = select_source(picture, inventory)
    path = source_path(picture.id, provenance)
    LegacyPictureFiles.open(path) do |file|
      source = AlbumImage.new(file, filename: picture.filename)
      raise Unresolved, 'Source checksum differs from review or inventory' unless source.sha256 == provenance[:sha256]

      blob = nil
      committed = AlbumImageStaging.with_batch do |batch|
        blob = batch.prepare(source, metadata: provenance)
        picture.with_lock do
          raise Unresolved, 'Picture changed during preparation' if picture.image.attached? || picture.filename != provenance[:filename]

          picture.image = blob
          picture.save!(touch: false)
        end
      end
      raise Unresolved, 'Attachment did not commit' unless committed

      blob
    end
  end

  def select_source(picture, inventory)
    review = @reviews[picture.id]
    verified_size = %w[large medium].find { |size| inventory.dig('sources', size, 'status') == 'valid' } if inventory['filename_issue'].nil?
    if review && verified_size != 'large'
      identifies_picture = review['filename'] == picture.filename && review['decision'].is_a?(String) && review['decision'].present?
      raise Unresolved, 'Review must identify the picture and document the decision' unless identifies_picture

      size, origin, sha256, decision = review.values_at('size', 'origin', 'sha256', 'decision')
    elsif verified_size
      size = verified_size
      origin = 'live'
      sha256 = inventory.fetch('sources').fetch(size).fetch('sha256')
      decision = "inventory verified #{size} source"
    else
      raise Unresolved, 'Review required for a small, shared or missing source'
    end

    unless LegacyPictureFiles::SIZES.include?(size) && (origin == 'live' || (origin == 'backup' && size == 'large')) && /\A[0-9a-f]{64}\z/.match?(sha256)
      raise Unresolved, 'Invalid source review'
    end

    { legacy: true, filename: picture.filename, source_size: size, origin: origin, sha256: sha256, degraded: size != 'large', review_decision: decision }
  end

  def source_path(id, source)
    if source[:origin] == 'backup'
      directory = @recovery
      basename = "#{id}-#{source.fetch(:sha256)}"
    else
      directory = @root.join(source.fetch(:source_size))
      basename = source.fetch(:filename)
    end
    raise Unresolved, 'Source directory resolves through a symlink' unless directory.realpath == directory

    directory.join(basename)
  end

  def manifest_entry(picture, blob)
    provenance = blob.metadata.slice('legacy', 'source_size', 'origin', 'filename', 'sha256', 'degraded', 'review_decision')
    provenance.merge(type: 'picture', environment: @environment, id: picture.id, album_id: picture.photo_album_id, blob_key: blob.key)
  end

  def write(record)
    @output.puts(JSON.generate(record))
    @output.flush
  end
end
