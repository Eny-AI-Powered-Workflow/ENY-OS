# /home/obed/Documents/Eny_consulting/Eny_consulting/backend/app/services/student_payments_service.py
from datetime import date
import re
from typing import Any
from urllib.parse import quote

import httpx
from fastapi import HTTPException

from app.core.config import settings
from app.services.ghl_service import ghl_service


class StudentPaymentsService:
    """Read GHL and Paystack payment facts without copying them into local storage."""

    @staticmethod
    def _amount_minor(value: Any) -> int | None:
        if value is None:
            return None
        try:
            amount = float(value)
            return int(round(amount * 100))
        except (TypeError, ValueError):
            return None

    @staticmethod
    def _text(value: Any) -> str | None:
        if value is None:
            return None
        text = str(value).strip()
        return text or None

    @staticmethod
    def _paystack_amount_minor(value: Any) -> int | None:
        if value is None:
            return None
        try:
            return int(value)
        except (TypeError, ValueError):
            return None

    @classmethod
    def _normalize_ghl_transaction(cls, transaction: dict[str, Any]) -> dict[str, Any] | None:
        currency = str(transaction.get("currency") or "").upper()
        if not currency:
            return None
        return {
            "transaction_id": cls._text(transaction.get("_id") or transaction.get("id")),
            "provider": "ghl",
            "customer_id": cls._text(transaction.get("contactId")),
            "amount_minor": cls._amount_minor(transaction.get("amount")),
            "currency": currency,
            "status": cls._text(transaction.get("status")) or "unknown",
            "action": cls._text(transaction.get("paymentMethod")),
            "transaction_date": cls._text(transaction.get("createdAt") or transaction.get("fulfilledAt")),
            "reference": cls._text(
                transaction.get("entityId")
                or transaction.get("subscriptionId")
                or transaction.get("_id")
                or transaction.get("id")
            ),
            "customer_name": cls._text(transaction.get("contactName")),
            "customer_email": cls._text(transaction.get("contactEmail")),
        }

    async def list_ghl_transactions(
        self,
        page: int,
        per_page: int,
        from_date: date | None = None,
        to_date: date | None = None,
    ) -> dict[str, Any]:
        """Read GHL transaction facts through the existing GHL private integration."""
        if not settings.GHL_PRIVATE_TOKEN or not settings.GHL_LOCATION_ID:
            raise HTTPException(
                status_code=503,
                detail={"code": "provider_not_configured", "provider": "ghl"},
            )
        try:
            payload = await ghl_service.list_payment_transactions(
                page=page,
                per_page=per_page,
                from_date=from_date,
                to_date=to_date,
            )
        except httpx.HTTPStatusError as exc:
            if exc.response.status_code == 401 or exc.response.status_code == 403:
                raise HTTPException(
                    status_code=502,
                    detail={
                        "code": "provider_access_denied",
                        "provider": "ghl",
                        "message": "GHL denied API access. Verify that the private integration has payment read scopes.",
                    },
                ) from exc
            raise HTTPException(
                status_code=502,
                detail={"code": "provider_unavailable", "provider": "ghl", "message": "GHL payment data is unavailable."},
            ) from exc
        except (httpx.HTTPError, RuntimeError, ValueError) as exc:
            raise HTTPException(
                status_code=502,
                detail={"code": "provider_unavailable", "provider": "ghl", "message": "GHL payment data is unavailable."},
            ) from exc

        records = [
            record
            for record in (self._normalize_ghl_transaction(item) for item in payload["data"])
            if record is not None
        ]
        total_count = payload.get("totalCount")
        return {
            "provider": "ghl",
            "records": records,
            "page": page,
            "per_page": per_page,
            "has_more": (page - 1) * per_page + len(payload["data"]) < total_count
            if isinstance(total_count, int)
            else len(payload["data"]) >= per_page,
        }

    @classmethod
    def _normalize_paystack_transaction(cls, transaction: dict[str, Any]) -> dict[str, Any] | None:
        currency = str(transaction.get("currency") or "").upper()
        if currency != "NGN":
            return None
        customer = transaction.get("customer") or {}
        name = " ".join(
            part
            for part in (
                cls._text(customer.get("first_name")),
                cls._text(customer.get("last_name")),
            )
            if part
        ) or cls._text(customer.get("name"))
        return {
            "transaction_id": cls._text(transaction.get("id")),
            "provider": "paystack",
            "customer_id": cls._text(customer.get("id")),
            "amount_minor": cls._paystack_amount_minor(transaction.get("amount")),
            "currency": currency,
            "status": cls._text(transaction.get("status")) or "unknown",
            "action": None,
            "transaction_date": cls._text(transaction.get("paid_at") or transaction.get("created_at")),
            "reference": cls._text(transaction.get("reference")),
            "customer_name": name,
            "customer_email": cls._text(customer.get("email")),
        }

    async def list_paystack_transactions(
        self,
        page: int,
        per_page: int,
        from_date: date | None = None,
        to_date: date | None = None,
    ) -> dict[str, Any]:
        """Read NGN payment facts from Paystack; keep it separate from GHL."""
        if not settings.PAYSTACK_SECRET_KEY:
            raise HTTPException(
                status_code=503,
                detail={"code": "provider_not_configured", "provider": "paystack"},
            )
        params: dict[str, Any] = {"page": page, "perPage": per_page}
        if from_date:
            params["from"] = from_date.isoformat()
        if to_date:
            params["to"] = to_date.isoformat()
        try:
            async with httpx.AsyncClient(timeout=20.0) as client:
                response = await client.get(
                    f"{settings.PAYSTACK_BASE_URL.rstrip('/')}/transaction",
                    params=params,
                    headers={"Authorization": f"Bearer {settings.PAYSTACK_SECRET_KEY}"},
                )
                response.raise_for_status()
            payload = response.json()
            if payload.get("status") is not True:
                raise HTTPException(status_code=502, detail="Paystack did not return transaction data")
        except HTTPException:
            raise
        except httpx.HTTPStatusError as exc:
            if exc.response.status_code == 429:
                raise HTTPException(status_code=503, detail="Paystack rate limit reached; retry later") from exc
            raise HTTPException(status_code=502, detail="Paystack transaction read failed") from exc
        except (httpx.HTTPError, ValueError) as exc:
            raise HTTPException(status_code=502, detail="Paystack is unavailable or returned an invalid response") from exc

        source_records = payload.get("data") or []
        records = [
            record
            for record in (self._normalize_paystack_transaction(item) for item in source_records)
            if record is not None
        ]
        pagination = payload.get("meta", {}).get("pagination", {})
        page_count = pagination.get("pageCount")
        return {
            "provider": "paystack",
            "records": records,
            "page": page,
            "per_page": per_page,
            "has_more": page < page_count if isinstance(page_count, int) else len(source_records) >= per_page,
        }

    async def verify_paystack_transaction(self, reference: str) -> dict[str, Any]:
        """Recheck one Paystack transaction; Paystack remains authoritative for its own records."""
        if not re.fullmatch(r"[A-Za-z0-9.=-]{1,100}", reference):
            raise HTTPException(status_code=422, detail="Invalid Paystack transaction reference")
        if not settings.PAYSTACK_SECRET_KEY:
            raise HTTPException(
                status_code=503,
                detail={"code": "provider_not_configured", "provider": "paystack"},
            )
        encoded_reference = quote(reference, safe="")
        try:
            async with httpx.AsyncClient(timeout=20.0) as client:
                response = await client.get(
                    f"{settings.PAYSTACK_BASE_URL.rstrip('/')}/transaction/verify/{encoded_reference}",
                    headers={"Authorization": f"Bearer {settings.PAYSTACK_SECRET_KEY}"},
                )
                response.raise_for_status()
            payload = response.json()
            if payload.get("status") is not True:
                raise HTTPException(status_code=404, detail="Paystack did not find this transaction reference")
            transaction = payload.get("data")
            if not isinstance(transaction, dict) or str(transaction.get("reference") or "") != reference:
                raise HTTPException(status_code=502, detail="Paystack returned a mismatched transaction reference")
        except HTTPException:
            raise
        except httpx.HTTPStatusError as exc:
            if exc.response.status_code == 429:
                raise HTTPException(status_code=503, detail="Paystack rate limit reached; retry later") from exc
            if exc.response.status_code == 404:
                raise HTTPException(status_code=404, detail="Paystack transaction reference was not found") from exc
            raise HTTPException(status_code=502, detail="Paystack transaction verification failed") from exc
        except (httpx.HTTPError, ValueError) as exc:
            raise HTTPException(status_code=502, detail="Paystack is unavailable or returned an invalid response") from exc

        currency = str(transaction.get("currency") or "").upper()
        provider_status = self._text(transaction.get("status")) or "unknown"
        return {
            "provider": "paystack",
            "reference": reference,
            "provider_status": provider_status,
            "currency": currency,
            "amount_minor": self._paystack_amount_minor(transaction.get("amount")),
            "transaction_date": self._text(transaction.get("paid_at") or transaction.get("created_at")),
            "verification_status": "verified"
            if provider_status.lower() == "success" and currency == "NGN"
            else "not_confirmed",
        }


student_payments_service = StudentPaymentsService()
