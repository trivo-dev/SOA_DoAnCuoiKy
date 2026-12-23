from datetime import date

from django.db import IntegrityError, transaction
from django.db.models import ProtectedError, Q
from django.http import Http404
from django.utils.dateparse import parse_date
from rest_framework import status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response

from expenses.models import Category, Expense, ExpenseOperation
from expenses.events import event_expense_data, expense_snapshot
from expenses.pagination import ExpensePagination
from expenses.serializers import CategorySerializer, ExpenseSerializer
from soa_common.messaging import publish


class CategoryViewSet(viewsets.ModelViewSet):
    queryset = Category.objects.all()
    serializer_class = CategorySerializer
    http_method_names = ['get', 'post', 'head', 'options', 'delete']

    def destroy(self, request, *args, **kwargs):
        instance = self.get_object()
        try:
            instance.delete()
        except ProtectedError:
            return Response(
                {'detail': 'Không thể xóa danh mục đang được khoản chi sử dụng.'},
                status=status.HTTP_409_CONFLICT,
            )
        return Response(status=status.HTTP_204_NO_CONTENT)


class ExpenseViewSet(viewsets.ModelViewSet):
    serializer_class = ExpenseSerializer
    pagination_class = ExpensePagination

    def get_queryset(self):
        queryset = Expense.objects.filter(user_id=self.request.user.id, is_deleted=False).select_related('category')
        params = self.request.query_params

        category_id = params.get('category') or params.get('category_id')
        if category_id:
            try:
                queryset = queryset.filter(category_id=int(category_id))
            except ValueError as error:
                raise ValidationError({'category': 'Danh mục không hợp lệ.'}) from error

        if params.get('has_receipt') == 'true':
            queryset = queryset.exclude(receipt_image_path='')

        for key, lookup in [('from', 'spent_at__gte'), ('to', 'spent_at__lte')]:
            raw_date = params.get(key)
            if raw_date:
                parsed_date = parse_date(raw_date)
                if parsed_date is None:
                    raise ValidationError({key: 'Ngày cần có định dạng YYYY-MM-DD.'})
                queryset = queryset.filter(**{lookup: parsed_date})

        query = params.get('q', '').strip()
        if query:
            queryset = queryset.filter(Q(merchant__icontains=query) | Q(note__icontains=query) | Q(category__name__icontains=query))

        expense_status = params.get('status')
        if expense_status:
            if expense_status not in Expense.Status.values:
                raise ValidationError({'status': 'Trạng thái không hợp lệ.'})
            queryset = queryset.filter(status=expense_status)

        wallet_id = params.get('wallet_id')
        if wallet_id:
            try:
                queryset = queryset.filter(wallet_id=int(wallet_id))
            except ValueError as error:
                raise ValidationError({'wallet_id': 'Ví không hợp lệ.'}) from error

        return queryset

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        scan_job_id = serializer.validated_data.get('scan_job_id')
        client_request_id = serializer.validated_data.get('client_request_id')
        if scan_job_id is not None or client_request_id is not None:
            existing = Expense.objects.filter(user_id=request.user.id).filter(
                Q(scan_job_id=scan_job_id) if scan_job_id is not None else Q(client_request_id=client_request_id)
            ).first()
            if existing:
                return Response(self.get_serializer(existing).data, status=status.HTTP_200_OK)

        try:
            self.perform_create(serializer)
        except IntegrityError:
            # The unique constraint closes the race between simultaneous retries.
            if scan_job_id is None and client_request_id is None:
                raise
            existing = Expense.objects.filter(user_id=request.user.id).filter(
                Q(scan_job_id=scan_job_id) if scan_job_id is not None else Q(client_request_id=client_request_id)
            ).first()
            if existing is None:
                raise
            return Response(self.get_serializer(existing).data, status=status.HTTP_200_OK)

        headers = self.get_success_headers(serializer.data)
        return Response(serializer.data, status=status.HTTP_201_CREATED, headers=headers)

    @action(detail=False, methods=['get'], url_path='scan-links')
    def scan_links(self, request):
        raw_ids = request.query_params.get('scan_job_ids', '')
        try:
            scan_ids = {int(value) for value in raw_ids.split(',') if value}
        except ValueError as error:
            raise ValidationError({'scan_job_ids': 'Danh sách scan_job_ids không hợp lệ.'}) from error
        if len(scan_ids) > 500 or any(value < 1 for value in scan_ids):
            raise ValidationError({'scan_job_ids': 'Danh sách scan_job_ids không hợp lệ.'})
        links = Expense.objects.filter(
            user_id=request.user.id,
            scan_job_id__in=scan_ids,
        ).values('scan_job_id', 'id', 'status', 'pending_action')
        return Response(list(links))

    def perform_create(self, serializer):
        with transaction.atomic():
            expense = serializer.save(
                user_id=self.request.user.id,
                status=Expense.Status.PENDING,
                pending_action=Expense.PendingAction.CREATE,
            )
            operation = ExpenseOperation.objects.create(
                expense=expense,
                user_id=expense.user_id,
                action=ExpenseOperation.Action.CREATE,
                requested_data=expense_snapshot(expense),
            )
            publish(
                'expense.created',
                event_expense_data(expense),
                user_id=expense.user_id,
            )

    def update(self, request, *args, **kwargs):
        partial = kwargs.pop('partial', False)
        current = self.get_object()
        with transaction.atomic():
            expense = Expense.objects.select_for_update().select_related('category').get(
                pk=current.pk, user_id=request.user.id, is_deleted=False
            )
            if expense.pending_action and not (
                expense.status == Expense.Status.PENDING
                and expense.pending_action == Expense.PendingAction.CREATE
            ):
                return Response(
                    {'detail': 'Khoản chi đang có thao tác chờ xử lý.'},
                    status=status.HTTP_409_CONFLICT,
                )

            serializer = self.get_serializer(expense, data=request.data, partial=partial)
            serializer.is_valid(raise_exception=True)
            old_data = expense_snapshot(expense)
            new_data = {
                **old_data,
                **{key: value for key, value in serializer.validated_data.items()},
            }
            if 'category' in new_data and isinstance(new_data['category'], Category):
                new_data['category_id'] = new_data.pop('category').pk
            if 'amount' in new_data:
                new_data['amount'] = int(new_data['amount'])
            if 'spent_at' in new_data and isinstance(new_data['spent_at'], date):
                new_data['spent_at'] = new_data['spent_at'].isoformat()

            if expense.status == Expense.Status.REJECTED:
                values = {**expense_snapshot(expense), **serializer.validated_data}
                values['category_id'] = values.pop('category').pk if isinstance(values.get('category'), Category) else values.get('category_id')
                source_scan_job_id = expense.scan_job_id
                if source_scan_job_id is not None:
                    expense.scan_job_id = None
                    expense.save(update_fields=['scan_job_id', 'updated_at'])
                values.pop('expense_id', None)
                values.pop('category_name', None)
                expense = Expense.objects.create(
                    user_id=expense.user_id,
                    wallet_id=values['wallet_id'],
                    category_id=values['category_id'],
                    amount=values['amount'],
                    spent_at=values['spent_at'],
                    merchant=values.get('merchant', ''),
                    note=values.get('note', ''),
                    receipt_image_path=values.get('receipt_image_path', ''),
                    scan_job_id=source_scan_job_id,
                    client_request_id=values.get('client_request_id'),
                    status=Expense.Status.PENDING,
                    pending_action=Expense.PendingAction.CREATE,
                )
                operation = ExpenseOperation.objects.create(
                    expense=expense,
                    user_id=expense.user_id,
                    action=ExpenseOperation.Action.CREATE,
                    requested_data=expense_snapshot(expense),
                )
                publish('expense.created', event_expense_data(expense), user_id=expense.user_id)
            elif expense.status == Expense.Status.COMPLETED:
                operation = ExpenseOperation.objects.create(
                    expense=expense,
                    user_id=expense.user_id,
                    action=ExpenseOperation.Action.UPDATE,
                    previous_data=old_data,
                    requested_data=new_data,
                )
                expense.pending_action = Expense.PendingAction.UPDATE
                expense.last_operation_error = ''
                expense.save(update_fields=['pending_action', 'last_operation_error', 'updated_at'])
                publish(
                    'expense.update_requested',
                    new_data,
                    user_id=expense.user_id,
                )
            else:
                return Response({'detail': 'Trạng thái khoản chi hiện không cho phép sửa.'}, status=status.HTTP_409_CONFLICT)

        expense.refresh_from_db()
        return Response(self.get_serializer(expense).data, status=status.HTTP_202_ACCEPTED)

    def destroy(self, request, *args, **kwargs):
        expense = self.get_object()
        with transaction.atomic():
            expense = Expense.objects.select_for_update().get(pk=expense.pk, user_id=request.user.id, is_deleted=False)
            if expense.pending_action and not (
                expense.status == Expense.Status.PENDING
                and expense.pending_action == Expense.PendingAction.CREATE
            ):
                return Response(
                    {'detail': 'Khoản chi đang có thao tác chờ xử lý.'},
                    status=status.HTTP_409_CONFLICT,
                )
            if expense.status == Expense.Status.REJECTED:
                expense.status = Expense.Status.CANCELLED
                expense.is_deleted = True
                expense.save(update_fields=['status', 'is_deleted', 'updated_at'])
                return Response(status=status.HTTP_204_NO_CONTENT)

            if expense.status == Expense.Status.PENDING:
                expense.cancel_requested = True
                expense.pending_action = Expense.PendingAction.DELETE
                expense.save(update_fields=['cancel_requested', 'pending_action', 'updated_at'])
                return Response(self.get_serializer(expense).data, status=status.HTTP_202_ACCEPTED)

            if expense.status != Expense.Status.COMPLETED:
                return Response({'detail': 'Trạng thái khoản chi hiện không cho phép xóa.'}, status=status.HTTP_409_CONFLICT)

            operation = ExpenseOperation.objects.create(
                expense=expense,
                user_id=expense.user_id,
                action=ExpenseOperation.Action.DELETE,
                previous_data=expense_snapshot(expense),
            )
            expense.status = Expense.Status.CANCEL_PENDING
            expense.pending_action = Expense.PendingAction.DELETE
            expense.last_operation_error = ''
            expense.save(update_fields=['status', 'pending_action', 'last_operation_error', 'updated_at'])
            publish('expense.delete_requested', {'expense_id': expense.pk}, user_id=expense.user_id)

        expense.refresh_from_db()
        return Response(self.get_serializer(expense).data, status=status.HTTP_202_ACCEPTED)
