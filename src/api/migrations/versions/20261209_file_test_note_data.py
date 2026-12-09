"""Test data migration: fill files.migration_test_note.

Revision ID: 20261209_file_test_note_data
Revises: 20261209_file_test_note
Create Date: 2026-12-09

Checks that a data change (UPDATE) also runs through the deploy flow.
Only rows where the column is still empty are filled, so manual values
are kept. Downgrade clears only the text this migration wrote.
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "20261209_file_test_note_data"
down_revision: Union[str, Sequence[str], None] = "20261209_file_test_note"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

NOTE = "updated by alembic migration"


def upgrade() -> None:
    op.execute(
        sa.text(
            "UPDATE files SET migration_test_note = :note "
            "WHERE migration_test_note IS NULL"
        ).bindparams(note=NOTE)
    )


def downgrade() -> None:
    op.execute(
        sa.text(
            "UPDATE files SET migration_test_note = NULL "
            "WHERE migration_test_note = :note"
        ).bindparams(note=NOTE)
    )
