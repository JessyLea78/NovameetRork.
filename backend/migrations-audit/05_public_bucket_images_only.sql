-- The public bucket only holds avatars and banners (JPEG from the app). Block any other file type
-- (HTML/SVG/scripts could otherwise be hosted on the project domain). Previous value: no type limit, 100 MB.
update storage.buckets
   set allowed_mime_types = array['image/jpeg','image/png','image/heic'],
       file_size_limit = 10485760
 where id = 'media';
select id, public, file_size_limit, allowed_mime_types from storage.buckets order by id;
