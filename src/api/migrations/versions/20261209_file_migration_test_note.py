"""Test migration: add files.migration_test_note.

Revision ID: 20261209_file_test_note
Revises: 20261119_file_uploaded_by
Create Date: 2026-12-09

Revision IDs must be at most 32 characters (alembic_version.version_num).

Checks the deploy-time migration flow (CodeBuild validation, then
migrate.sh on EC2). Nullable with no default, so existing rows and older
application code are unaffected. Remove it later with a new migration that
drops the column; do not delete this file once it has been deployed.
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "20261209_file_test_note"
down_revision: Union[str, Sequence[str], None] = "20261119_file_uploaded_by"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "files",
        sa.Column("migration_test_note", sa.Text(), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("files", "migration_test_note")
