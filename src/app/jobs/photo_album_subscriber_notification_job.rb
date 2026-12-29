class PhotoAlbumSubscriberNotificationJob < SubscriberNotificationJob
  def self.enqueue_for(album)
    enqueue_for_subscribers(album, User.where(notify_photo_album: true))
  end

  def perform(album_id, recipient_id)
    album = PhotoAlbum.find_by(id: album_id)
    deliver_to_subscriber(album, User.where(notify_photo_album: true), recipient_id) do |recipient|
      Mailer.notify_new_photo_album(recipient.email, album, album.user)
    end
  end
end
