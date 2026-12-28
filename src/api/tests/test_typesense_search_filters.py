"""Typesense dataset search filters include tags, topics, and dates."""

from datetime import datetime, timezone

from services.typesense_index import typesense_search_filter_by


def test_tag_and_topic_filters_apply_without_an_end_date():
    clause = typesense_search_filter_by(
        None,
        None,
        tags=["means-testing"],
        topics=["Water"],
    )
    assert "availability:=0" in clause
    assert "tags:=`means-testing`" in clause
    assert "topics:=`Water`" in clause


def test_date_filters_are_combined_with_tag_filters():
    start = datetime(2024, 1, 1, tzinfo=timezone.utc)
    end = datetime(2024, 12, 31, tzinfo=timezone.utc)
    clause = typesense_search_filter_by(
        None,
        "org-1",
        start_date=start,
        end_date=end,
        tags=["india"],
    )
    assert "organization_id:=org-1" in clause
    assert f"temporal_to:>={int(start.timestamp())}" in clause
    assert f"temporal_from:<={int(end.timestamp())}" in clause
    assert "tags:=`india`" in clause
