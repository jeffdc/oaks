-- Test seed data for oak_compendium test database
-- Loaded after the migrations (make test-db) as a minimal baseline: the
-- three data sources and the two subgenus roots.
--
-- Tests never read these rows. Each test builds its own data with the
-- fixture modules in test/support/fixtures/ and asserts only on rows it
-- created, so changing the seeds needs no test change.

-- =============================================================================
-- Sources
-- =============================================================================

-- Oak Compendium has no kind here: there can be only one source of its
-- kind, and tests make their own (oak_compendium_fixture/0) rather than
-- read this row.
INSERT INTO sources (id, source_type, kind, name, description, url) VALUES
  (1, 'website', 'inaturalist', 'iNaturalist', 'Authoritative taxonomy and species list', 'https://www.inaturalist.org'),
  (2, 'website', 'website', 'Oaks of the World', 'Rich descriptive data (morphology, distribution)', 'https://oaksoftheworld.fr'),
  (3, 'personal_observation', NULL, 'Oak Compendium', 'Field notes and curated content', NULL);

-- =============================================================================
-- Taxa
-- =============================================================================

-- The genus row (id 1) is created by the taxa migration; these hang from it.
INSERT INTO taxa (id, name, level, parent_id, author) VALUES
  (2, 'Quercus', 'subgenus', 1, '(L.) Oerst.'),
  (3, 'Lobatae', 'subgenus', 1, '(Loudon) Menitsky');
