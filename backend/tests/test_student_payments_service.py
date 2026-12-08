import os

os.environ.setdefault("SUPABASE_URL", "https://example.supabase.co")
os.environ.setdefault("SUPABASE_JWT_SECRET", "test-placeholder")
os.environ.setdefault("SUPABASE_SERVICE_ROLE_KEY", "test-placeholder")
os.environ.setdefault("SUPABASE_ANON_KEY", "test-placeholder")
os.environ.setdefault("DATABASE_URL", "postgresql://test:test@localhost/test")
os.environ.setdefault("ANTHROPIC_API_KEY", "test-placeholder")

import pytest
from fastapi import HTTPException

from app.api.v1.endpoints.student_success import router
from app.core.config import settings
from app.services.student_payments_service import StudentPaymentsService


def _required_scopes(route):
    return {
        cell.cell_contents
        for dependency in route.dependant.dependencies
        for cell in (dependency.call.__closure__ or ())
        if isinstance(cell.cell_contents, str)
    }


def test_payment_routes_require_ghl_and_paystack_scopes():
    routes = {route.path: route for route in router.routes if hasattr(route, "dependant")}
    assert "payments:ghl:read" in _required_scopes(routes["/payments/ghl"])
    assert "payments:paystack:read" in _required_scopes(routes["/payments/paystack"])


def test_normalize_ghl_transaction_maps_minimum_fields():
    record = StudentPaymentsService._normalize_ghl_transaction({
        "_id": "txn-1",
        "contactId": "contact-1",
        "contactName": "Ada Okafor",
        "contactEmail": "ada@example.com",
        "currency": "USD",
        "amount": 997,
        "status": "succeeded",
        "paymentMethod": "card",
        "createdAt": "2026-09-01T12:00:00Z",
        "entityId": "order-1",
    })
    assert record == {
        "transaction_id": "txn-1",
        "provider": "ghl",
        "customer_id": "contact-1",
        "amount_minor": 99700,
        "currency": "USD",
        "status": "succeeded",
        "action": "card",
        "transaction_date": "2026-09-01T12:00:00Z",
        "reference": "order-1",
        "customer_name": "Ada Okafor",
        "customer_email": "ada@example.com",
    }


def test_normalize_paystack_keeps_only_ngn_and_minimum_fields():
    record = StudentPaymentsService._normalize_paystack_transaction({
        "id": 23,
        "amount": 125000,
        "currency": "NGN",
        "status": "success",
        "reference": "ps-ref-1",
        "paid_at": "2026-09-01T12:00:00Z",
        "customer": {"first_name": "Ada", "last_name": "Okafor", "email": "ada@example.com"},
    })
    assert record["provider"] == "paystack"
    assert record["amount_minor"] == 125000
    assert record["currency"] == "NGN"
    assert record["customer_name"] == "Ada Okafor"
    assert StudentPaymentsService._normalize_paystack_transaction({"currency": "USD"}) is None
