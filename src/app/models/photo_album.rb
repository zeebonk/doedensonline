class PhotoAlbum < ApplicationRecord
  validates :title, :description, presence: true
  belongs_to :user
  before_destroy :lock_for_deletion, prepend: true
  has_many :photo_album_pictures, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :photo_album
  has_many :photo_album_comments, dependent: :destroy

  private

  def lock_for_deletion
    return unless persisted?

    self.class.lock.find(id)
    association(:photo_album_pictures).reset
  end
end
