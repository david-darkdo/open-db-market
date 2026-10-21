-- Store an administrator-selected visual identity for each plan.
ALTER TABLE public.plans
  ADD COLUMN IF NOT EXISTS icon_key text NOT NULL DEFAULT 'package';

ALTER TABLE public.plans
  ADD CONSTRAINT plans_icon_key_check
  CHECK (icon_key IN (
    'package','boxes','package-check','building','gem','crown',
    'wrench','paintbrush','hard-hat','briefcase','sparkles','scissors'
  ));

COMMENT ON COLUMN public.plans.icon_key IS
  'Lucide icon key selected in Command Center; product plans use product icon keys and service plans use service icon keys.';
