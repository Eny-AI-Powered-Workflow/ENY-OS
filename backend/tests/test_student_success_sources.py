import os

os.environ.setdefault("SUPABASE_URL", "https://example.supabase.co")
os.environ.setdefault("SUPABASE_JWT_SECRET", "test-placeholder")
os.environ.setdefault("SUPABASE_SERVICE_ROLE_KEY", "test-placeholder")
os.environ.setdefault("SUPABASE_ANON_KEY", "test-placeholder")
os.environ.setdefault("DATABASE_URL", "postgresql://test:test@localhost/test")
os.environ.setdefault("ANTHROPIC_API_KEY", "test-placeholder")

from unittest.mock import AsyncMock

import pytest
from fastapi import HTTPException

from app.core.config import settings
from app.services import student_success_service as service_module
from app.services.student_success_service import StudentSuccessService
from app.services.student_program_sheet_service import StudentProgramSheetService


def test_program_sheet_parser_maps_header_aliases_and_normalizes_email():
    records = StudentProgramSheetService._parse_values([
        ["Student Email", "Program Name", "Cohort", "Attendance Status", "Assignment Completion", "Capstone Progress"],
        [" ADA@EXAMPLE.COM ", "Business Analysis", "2026-Q3", "8/10", "Submitted", "In progress"],
    ], max_rows=10)
    assert records["ada@example.com"][0]["program"] == "Business Analysis"
    assert records["ada@example.com"][0]["attendance"] == "8/10"


@pytest.mark.asyncio
async def test_student_join_uses_ghl_contact_and_program_sheet(monkeypatch):
    service = StudentSuccessService()
    monkeypatch.setattr(settings, "CUSTOMER_SUCCESS_SHEETS_SERVICE_ACCOUNT_JSON", "configured")
    monkeypatch.setattr(settings, "CUSTOMER_SUCCESS_PROGRAM_SHEET_ID", "sheet-id")
    monkeypatch.setattr(settings, "CUSTOMER_SUCCESS_PROGRAM_SHEET_RANGE", "Program!A1:Z5001")
    monkeypatch.setattr(
        service_module.ghl_service,
        "get_student_pipeline_offers",
        AsyncMock(return_value=[{
            "id": "pipeline-1",
            "title": "AI Accelerator",
            "currency": "USD",
            "pipeline_name": "AI-Accelerator-Offer",
        }]),
    )
    monkeypatch.setattr(
        service_module.ghl_service,
        "get_pipeline_opportunity_contacts",
        AsyncMock(return_value={
            "opportunities": [{"contactId": "ghl-123"}],
            "meta": {},
        }),
    )
    monkeypatch.setattr(
        service_module.ghl_service,
        "get_contacts_by_ids",
        AsyncMock(return_value={"ghl-123": {
            "id": "ghl-123",
            "name": "Ada Student",
            "email": "ADA@example.com",
            "tags": ["cs-ai-buyer", "kj-course: ai core program"],
        }}),
    )
    monkeypatch.setattr(
        service_module.ghl_service,
        "normalize_contact",
        staticmethod(lambda contact: {
            "name": contact["name"],
            "email": contact["email"].strip().lower(),
        }),
    )
    monkeypatch.setattr(
        service_module.student_program_sheet_service,
        "records_by_email",
        AsyncMock(return_value={"ada@example.com": [{
            "program": "AI Accelerator",
            "cohort": "Q3",
            "attendance": "8/10",
            "assignment_status": "Submitted",
            "capstone_status": "In progress",
        }]}),
    )

    result = await service.list_students("pipeline-1", 1, 25)

    assert result["sources"]["roster"] == "ghl_pipeline"
    assert result["students"][0]["id"] == "ghl-123"
    assert result["students"][0]["course_entitlement"] == "verified"
    assert result["students"][0]["program"] == "AI Accelerator"
