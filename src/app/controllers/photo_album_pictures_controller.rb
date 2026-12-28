class PhotoAlbumPicturesController < ApplicationController
  layout 'default'

  before_action :load_photo_album
  before_action :check_photo_album_author, only: %i[create destroy_many]
  around_action :with_photo_album_writes, only: %i[create destroy_many]

  # GET /photo_albums/:photo_album_id/pictures
  def index
    load_pictures
  end

  # POST /photo_albums/:photo_album_id/pictures
  def create
    files = Array(params['file']).compact_blank

    if files.empty?
      flash.now[:error] = t('flash.photo_albums.no_pictures_selected_upload')
    elsif add_pictures(files)
      flash.now[:notice] = t('flash.photo_albums.pictures_added')
    else
      flash.now[:error] = t('flash.photo_albums.some_pictures_failed')
    end

    load_pictures
    render action: 'index'
  end

  # POST /photo_albums/:photo_album_id/pictures/destroy_many
  def destroy_many
    if params[:selected].blank?
      flash.now[:error] = t('flash.photo_albums.no_pictures_selected_destroy')
    else
      @photo_album.with_lock do
        selected = @photo_album.photo_album_pictures.where(id: params[:selected])
        if selected.count >= @photo_album.photo_album_pictures.count
          flash.now[:error] = t('flash.photo_albums.cannot_destroy_last_picture')
        else
          selected.each(&:destroy!)
          flash.now[:notice] = t('flash.photo_albums.pictures_destroyed')
        end
      end
    end

    load_pictures
    render action: 'index'
  end

  private

  def add_pictures(files)
    PhotoAlbumUpload.call(@photo_album, files)
  rescue StandardError => e
    Rails.logger.error("Photo upload failed for album #{@photo_album.id}: #{e.class}")
    false
  end

  def load_pictures
    @pictures = @photo_album.photo_album_pictures.includes(image_attachment: :blob)
  end

  def load_photo_album
    @photo_album = PhotoAlbum.find_by(id: params[:photo_album_id])
    unless @photo_album
      flash[:error] = t('flash.photo_albums.album_not_found')
      redirect_to photo_albums_path
    end
  end

  def check_photo_album_author
    user_is_author @photo_album
  end
end
