-- Additive persistent image storage for ReLoop listings.
CREATE TABLE IF NOT EXISTS public.rl_image (
  id BIGSERIAL PRIMARY KEY,
  owner BIGINT NOT NULL,
  mime TEXT NOT NULL DEFAULT 'image/jpeg',
  full_data BYTEA NOT NULL,
  thumb BYTEA NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, DELETE ON public.rl_image TO reloop_app;
GRANT USAGE, SELECT ON SEQUENCE public.rl_image_id_seq TO reloop_app;
