FROM ruby:4.0.10-alpine

WORKDIR /app
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]

# build-base: compile native gem extensions (json, nio4r, puma, ...).
# imagemagick: runtime dependency of the mini_magick gem.
# imagemagick-jpeg: Alpine ships ImageMagick's JPEG coder separately. Uploads
#   are resized to JPEG; PNG, GIF and BMP are built into imagemagick itself.
RUN apk add --no-cache \
        build-base \
        imagemagick \
        imagemagick-jpeg \
        tzdata

COPY Gemfile Gemfile.lock ./
RUN bundle install

COPY . .

RUN SECRET_KEY_BASE_DUMMY=1 DO_STORAGE_SERVICE=local RAILS_ENV=production bundle exec rails assets:precompile
