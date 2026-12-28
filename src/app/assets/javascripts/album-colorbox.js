$(document).on('turbolinks:load', function() {
  $("a[rel='album']").colorbox({maxWidth:"85%", maxHeight:"85%", photo:true});
});

$(document).on('turbolinks:before-cache', function() {
  $.colorbox.remove()
});
