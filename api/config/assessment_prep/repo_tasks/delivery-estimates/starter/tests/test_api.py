from delivery.api import handle_estimate


def test_estimate_returns_iso_dates(estimator):
    status, body = handle_estimate(
        {
            "order_id": "A-100",
            "warehouse_id": "NYC-2",
            "carrier": "parcelco",
            "service": "express",
            "destination_region": "us-east",
            "placed_at": "2027-02-01T13:00:00Z",
        },
        estimator,
    )
    assert status == 200
    assert body == {
        "order_id": "A-100",
        "ship_date": "2027-02-02",
        "delivery_date": "2027-02-03",
        "destination_region": "us-east",
    }


def test_missing_fields_are_a_400(estimator):
    status, body = handle_estimate({"order_id": "A-101"}, estimator)
    assert status == 400
    assert "warehouse_id" in body["detail"]
