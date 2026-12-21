from soa_common.messaging import EventConsumer
from reports.aggregation import update_contribution


class ReportConsumer(EventConsumer):
    handlers = {
        'expense.confirmed': 'on_expense_confirmed',
        'expense.updated': 'on_expense_updated',
        'expense.deleted': 'on_expense_deleted',
    }

    def on_expense_confirmed(self, event):
        update_contribution(event)

    def on_expense_updated(self, event):
        update_contribution(event)

    def on_expense_deleted(self, event):
        update_contribution(event, deleted=True)
