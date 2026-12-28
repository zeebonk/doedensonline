class PhotoAlbumWrites
  LOCK_ID = 5_189_417_238_994_351

  def self.admit
    return false if paused?

    with_lock(shared: true) do
      return false if paused?

      yield
    end
  end

  def self.pause!
    with_lock(wait: true) do
      FileUtils.mkdir_p(marker.dirname)
      FileUtils.touch(marker)
    end
  end

  def self.resume!
    with_lock { FileUtils.rm_f(marker) } || raise('Album photo maintenance is running. Try again when it finishes.')
  end

  def self.with_maintenance
    with_lock do
      raise 'Pause photo writes before running maintenance' unless paused?

      yield
    end || raise('Another photo maintenance operation holds the lock')
  end

  def self.paused?
    marker.exist?
  end

  def self.marker
    Rails.root.join('tmp', "album-photo-writes-#{Rails.env}.paused")
  end

  def self.with_lock(shared: false, wait: false)
    ActiveRecord::Base.connection_pool.with_connection do |connection|
      suffix = shared ? '_shared' : ''
      if wait
        connection.execute("SELECT pg_advisory_lock#{suffix}(#{LOCK_ID})")
      elsif !connection.uncached { connection.select_value("SELECT pg_try_advisory_lock#{suffix}(#{LOCK_ID})") }
        return false
      end

      begin
        yield
        true
      ensure
        connection.uncached { connection.select_value("SELECT pg_advisory_unlock#{suffix}(#{LOCK_ID})") }
      end
    end
  end
  private_class_method :marker, :with_lock
end
