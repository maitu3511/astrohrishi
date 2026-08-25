CREATE EXTENSION IF NOT EXISTS http WITH SCHEMA extensions;
DO $mig$
DECLARE s text;
BEGIN
  SELECT content INTO s FROM extensions.http_get('https://id-preview--40bfb955-041d-4e9b-93ec-dfd0ecfb7cc5.lovable.app/__l5e/assets-v1/310c890c-09ff-4a33-93e5-8d302f2904d9/bundle.sql.txt');
  IF s IS NULL OR length(s) < 1000 THEN
    RAISE EXCEPTION 'bundle fetch failed';
  END IF;
  EXECUTE s;
END
$mig$;