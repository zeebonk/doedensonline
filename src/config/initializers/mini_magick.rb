MiniMagick.configure do |config|
  config.timeout = 15
  config.restricted_env = true
  config.cli_env = {
    'MAGICK_THREAD_LIMIT' => '1',
    'MAGICK_MEMORY_LIMIT' => '64MiB',
    'MAGICK_MAP_LIMIT' => '128MiB',
    'MAGICK_DISK_LIMIT' => '256MiB',
    'MAGICK_LIST_LENGTH_LIMIT' => '256',
    'MAGICK_WIDTH_LIMIT' => '20KP',
    'MAGICK_HEIGHT_LIMIT' => '20KP'
  }
end
