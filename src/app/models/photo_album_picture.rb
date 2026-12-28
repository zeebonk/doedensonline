class PhotoAlbumPicture < ApplicationRecord
  belongs_to :photo_album
  has_one_attached :image, dependent: false do |attachment|
    AlbumImage::BOUNDS.each_key do |size|
      attachment.variant size, **AlbumImage.transformations(size)
    end
  end

  validates :filename, presence: true, unless: -> { image.attached? }
  validate :validate_image, if: -> { image.attached? }

  before_create :assign_position
  before_destroy :remember_image, prepend: true
  after_destroy_commit :cleanup_images

  private

  def assign_position
    return if position

    max = PhotoAlbumPicture.where(photo_album_id: photo_album_id).maximum(:position) || 0
    self.position = max + 1
  end

  def validate_image
    blob = image.blob
    types = blob.metadata['legacy'] ? AlbumImage::FORMATS : AlbumImage::FORMATS.except('BMP')
    errors.add(:image, :invalid) unless types.values.any? { |type, *| type == blob.content_type } && blob.byte_size.to_i.between?(1, AlbumImage::MAX_BYTES)
  end

  def remember_image
    @destroyed_image_key = image.blob&.key
  end

  def cleanup_images
    AlbumImageCleanup.purge(@destroyed_image_key) if @destroyed_image_key
    LegacyPictureFiles.delete_unshared(id, filename)
  end
end
