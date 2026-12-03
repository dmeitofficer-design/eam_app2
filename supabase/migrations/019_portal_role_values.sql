-- ============================================================
-- EAM Platform - Migration 019
-- Adds: manager and store_keeper values to app_role
--
-- Both sit at role level 1 (viewer) in the client manager. Their
-- portal rights come from the portal helpers in 020, never from
-- role_level, so they can't pick up engineers / machine config.
--
-- Run this on its own before 020: a new enum value can't be
-- used in the same transaction that adds it.
-- ============================================================

ALTER TYPE public.app_role ADD VALUE IF NOT EXISTS 'manager';
ALTER TYPE public.app_role ADD VALUE IF NOT EXISTS 'store_keeper';
