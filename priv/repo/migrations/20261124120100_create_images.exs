defmodule Oaks.Repo.Migrations.CreateImages do
  use Ecto.Migration

  # Species photos imported from iNaturalist (docs/species-photos-plan.md,
  # Phase 3), the attempts that store their files, and the cleanups that
  # remove files no longer wanted. See Oaks.Images.
  #
  # The tables are raw SQL for their column check constraints, which add/3
  # no longer takes (ecto_sql 3.15). The SQL is what add/3 generated, so a
  # fresh database matches production's.
  def change do
    # species_id is restrict, not cascade: deleting a species must remove its
    # photos through Oaks.Images, which records their files for cleanup. path
    # is the published original's (Oaks.Storage.Images), nil until ready.
    # current_attempt_id is the attempt allowed to publish this photo
    # (image_import_attempts).
    execute(
      """
      CREATE TABLE "images" (
        "id" INTEGER PRIMARY KEY AUTOINCREMENT,
        "species_id" INTEGER NOT NULL
          CONSTRAINT "images_species_id_fkey" REFERENCES "species"("id") ON DELETE RESTRICT,
        "path" TEXT,
        "sort_order" INTEGER NOT NULL,
        "caption" TEXT,
        "creator" TEXT NOT NULL,
        "license" TEXT NOT NULL,
        "licenselink" TEXT,
        "sourcelink" TEXT NOT NULL,
        "inat_observation_id" INTEGER NOT NULL,
        "inat_photo_id" INTEGER NOT NULL,
        "uploader" TEXT NOT NULL,
        "lastchangedby" TEXT NOT NULL,
        "status" TEXT DEFAULT 'pending' NOT NULL
          CONSTRAINT "images_status" CHECK (status IN ('pending', 'ready', 'failed')),
        "last_error" TEXT,
        "current_attempt_id" INTEGER,
        "inserted_at" TEXT NOT NULL,
        "updated_at" TEXT NOT NULL
      )
      """,
      ~s(DROP TABLE "images")
    )

    create unique_index(:images, [:species_id, :inat_photo_id])
    create index(:images, [:species_id, :sort_order])

    # image_id is nilified, not deleted, with the image: a worker still
    # holding the attempt's lease must find it cancelled, and its cleanup
    # waits on it. stored_at is when all five files were stored: a worker
    # resuming the attempt then only has to publish it. The lease is the
    # claim a worker holds while it runs: no other worker may run the
    # attempt, and no cleanup may remove its files, until the lease ends.
    execute(
      """
      CREATE TABLE "image_import_attempts" (
        "id" INTEGER PRIMARY KEY AUTOINCREMENT,
        "image_id" INTEGER
          CONSTRAINT "image_import_attempts_image_id_fkey" REFERENCES "images"("id") ON DELETE SET NULL,
        "original_path" TEXT NOT NULL,
        "photo_url" TEXT NOT NULL,
        "state" TEXT DEFAULT 'queued' NOT NULL
          CONSTRAINT "image_import_attempts_state"
          CHECK (state IN ('queued', 'running', 'published', 'failed', 'cancelled')),
        "stored_at" TEXT,
        "lease_token" TEXT,
        "lease_until" TEXT,
        "tries" INTEGER DEFAULT 0 NOT NULL,
        "last_error" TEXT,
        "inserted_at" TEXT NOT NULL,
        "updated_at" TEXT NOT NULL
      )
      """,
      ~s(DROP TABLE "image_import_attempts")
    )

    create unique_index(:image_import_attempts, [:original_path])
    create index(:image_import_attempts, [:image_id])
    create index(:image_import_attempts, [:state])

    # No foreign keys: a cleanup outlives the image, species and attempts it
    # removes files for.
    execute(
      """
      CREATE TABLE "image_cleanups" (
        "id" INTEGER PRIMARY KEY AUTOINCREMENT,
        "paths" TEXT NOT NULL,
        "attempt_ids" TEXT NOT NULL,
        "reason" TEXT NOT NULL,
        "image_id" INTEGER,
        "species_id" INTEGER,
        "state" TEXT DEFAULT 'deleting' NOT NULL
          CONSTRAINT "image_cleanups_state" CHECK (state IN ('deleting', 'invalidating', 'done')),
        "invalidation_id" TEXT,
        "tries" INTEGER DEFAULT 0 NOT NULL,
        "last_error" TEXT,
        "completed_at" TEXT,
        "inserted_at" TEXT NOT NULL,
        "updated_at" TEXT NOT NULL
      )
      """,
      ~s(DROP TABLE "image_cleanups")
    )

    create index(:image_cleanups, [:state])
  end
end
