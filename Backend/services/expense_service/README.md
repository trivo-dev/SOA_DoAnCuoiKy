# Expense Service

Owns expense and category data. It runs independently on port `8003`; it stores only external `user_id` and `wallet_id` references. Receipt image bytes live in Firebase Storage and the Expense record stores `receipt_image_path`.

## API

All routes require the backend JWT issued by `auth-service`.

| Method | Path | Behavior |
|---|---|---|
| GET, POST | `/api/expenses/` | List/create; create returns `pending` while Wallet processes the debit |
| GET, PATCH, DELETE | `/api/expenses/<id>/` | Read/update/delete the current user's expense |
| GET, POST | `/api/categories/` | List/create categories |
| DELETE | `/api/categories/<id>/` | Delete an unused category; returns `409` while any expense uses it |

Expense filters: `category`, `from`, `to`, `q`, `status`, `wallet_id`, and `page`. Dates use `YYYY-MM-DD`; page size is fixed at 20. Amounts are integer VND.

## Saga events

All events use the shared RabbitMQ envelope and transactional outbox. Events correlate on `(user_id, expense_id)`; the operation UUID remains internal to Expense and is not required in cross-service payloads.

| Event | Direction | Purpose |
|---|---|---|
| `expense.created` | Expense → Wallet | Create/debit command; `expense_id`, `wallet_id`, `amount` |
| `wallet.debited` | Wallet → Expense | Successful create reply; `expense_id`, `wallet_id`, `amount` |
| `wallet.debit_rejected` | Wallet → Expense | Failed create/update command; `expense_id`, nullable `wallet_id`, `reason` |
| `expense.update_requested` | Expense → Wallet | Update command; full new Expense snapshot including `wallet_id` and `amount` |
| `wallet.expense_updated` | Wallet → Expense | Successful update reply; `expense_id`, `wallet_id`, `amount` |
| `expense.delete_requested` | Expense → Wallet | Delete/reversal command; `expense_id` |
| `wallet.refunded` | Wallet → Expense | Successful reversal reply; `expense_id`, `wallet_id`, `amount` |
| `expense.confirmed` / `expense.rejected` | Expense → downstream | Create outcome facts after Wallet reply |
| `expense.updated` / `expense.deleted` | Expense → downstream | Update/delete facts after Wallet confirms the operation |

The `*_requested` commands keep Wallet instructions distinct from downstream facts. Wallet listens only to these commands and `expense.created`; it ignores the final `expense.updated` and `expense.deleted` facts so it cannot debit or refund twice. The shared contract currently assigns `expense.updated` and `expense.deleted` both command and downstream-fact meanings, and it does not define success replies for update/delete. Keep the distinct command/reply names above until the group resolves that contract gap.

Wallet processes an update atomically: it reverses the old debit, then attempts the replacement debit, including when the amount and wallet are unchanged so the ledger reflects the edit. If the new debit fails, the old reversal remains and the update is rejected; Expense marks the record rejected because it is no longer charged. On success Wallet emits `wallet.expense_updated`; on rejection it emits `wallet.debit_rejected`. A `wallet.balance_negative` notification may be emitted alongside a rejection, but Expense does not use it to resolve the saga.

Statuses are `pending`, `completed`, `rejected`, `cancel_pending`, and `cancelled`. Deleting a pending creation records the cancellation request and waits for Wallet's debit result: a successful debit triggers `expense.delete_requested`, while a rejection soft-cancels the expense. Deleting a completed expense waits for `wallet.refunded` before marking it cancelled and publishing `expense.deleted`. Editing a rejected expense creates a new expense ID. Editing a completed expense keeps its ID and old snapshot until Wallet confirms the update; if Wallet rejects it after reversing the old debit, Expense marks it rejected.

## Local development

The project Docker Compose starts Expense web, relay, and consumer services. With Docker Desktop running and `Backend/.env` configured, run from `Backend`:

```powershell
docker compose up -d --build
docker compose ps
```

The `wallet-service` is not currently included in this repository's Compose stack. Expense UI wallet selection and end-to-end Saga require the Wallet owner to add that service and implement the event acknowledgements described above.
