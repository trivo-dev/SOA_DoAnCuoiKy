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
| `expense.update_requested` | Expense → Wallet | Update command; `expense_id`, new `wallet_id` and `amount` |
| `wallet.expense_updated` | Wallet → Expense | Successful update reply; `expense_id`, `wallet_id`, `amount` |
| `expense.delete_requested` | Expense → Wallet | Delete/reversal command; `expense_id` |
| `wallet.refunded` | Wallet → Expense | Successful reversal reply; `expense_id`, `wallet_id`, `amount` |
| `expense.confirmed` / `expense.rejected` | Expense → downstream | Create outcome facts after Wallet reply |
| `expense.updated` / `expense.deleted` | Expense → downstream | Update/delete facts after Wallet confirms the operation |

The `*_requested` commands keep Wallet instructions distinct from downstream facts. Wallet must consume `expense.update_requested` and `expense.delete_requested`, then emit `wallet.expense_updated` and `wallet.refunded` after successful processing. Expense already handles these replies; until Wallet implements them, update and delete operations remain pending. After the Saga succeeds, Expense publishes `expense.updated` and `expense.deleted` as downstream facts.

Wallet must process an update atomically: reverse the old ledger and apply the new debit in one transaction. If the new debit fails, Wallet must roll back the reversal and emit `wallet.debit_rejected`, leaving the original ledger intact. When `wallet_id` and `amount` are unchanged, Wallet should acknowledge the update without touching the ledger. A `wallet.balance_negative` notification may be emitted alongside a rejection, but Expense does not use it to resolve the saga.

Statuses are `pending`, `completed`, `rejected`, `cancel_pending`, and `cancelled`. Deleting a pending creation records the cancellation request and waits for Wallet's debit result: a successful debit triggers `expense.delete_requested`, while a rejection soft-cancels the expense. Deleting a completed expense waits for `wallet.refunded` before marking it cancelled and publishing `expense.deleted`. Editing a rejected expense creates a new expense ID. Editing a completed expense keeps its ID and old snapshot until Wallet confirms the atomic update; a rejected update preserves the old snapshot.

## Local development

The project Docker Compose starts Expense web, relay, and consumer services. With Docker Desktop running and `Backend/.env` configured, run from `Backend`:

```powershell
docker compose up -d --build
docker compose ps
```

The Compose stack includes `wallet-service`, `wallet-consumer`, and `wallet-relay`. End-to-end Expense Saga requires these Wallet services to consume the commands and publish the acknowledgements described above.
