import uuid

from django.db import IntegrityError, transaction
from django.db.models import Q, Sum
from rest_framework import status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response
from rest_framework.views import APIView

from soa_common.messaging import publish
from wallets.models import Income, LedgerEntry, Transfer, Wallet
from wallets.serializers import (
    IncomeReadSerializer,
    IncomeSerializer,
    LedgerSerializer,
    TransferReadSerializer,
    TransferSerializer,
    WalletCreateSerializer,
    WalletSerializer,
)


def ensure_default_wallet(user_id):
    try:
        wallet, _ = Wallet.objects.get_or_create(
            user_id=user_id,
            is_default=True,
            defaults={'name': 'Tiền mặt', 'type': 'Tiền mặt', 'balance': 0},
        )
        return wallet
    except IntegrityError:
        return Wallet.objects.get(user_id=user_id, is_default=True)


class WalletViewSet(viewsets.ModelViewSet):
    serializer_class = WalletSerializer

    @action(detail=False, methods=['get'], url_path='recipient')
    def recipient(self, request):
        provider = request.query_params.get('provider', '').strip()
        identifier = request.query_params.get('identifier', '').strip()
        if not provider or not identifier:
            raise ValidationError({'detail': 'Provider and identifier are required.'})
        matches = Wallet.objects.filter(
            connection_provider__iexact=provider,
            connection_identifier=identifier,
            is_demo_connection=True,
            archived=False,
        )
        if matches.count() != 1:
            raise ValidationError({'detail': 'No unique active wallet matches this receive code.'})
        wallet = matches.first()
        return Response({
            'user_id': wallet.user_id,
            'wallet_id': wallet.pk,
            'wallet_name': wallet.name,
            'provider': wallet.connection_provider,
            'identifier': wallet.connection_identifier,
        })

    def get_queryset(self):
        if not self.request.user.is_authenticated:
            return Wallet.objects.none()
        ensure_default_wallet(self.request.user.id)
        return Wallet.objects.filter(user_id=self.request.user.id, archived=False)

    def create(self, request, *args, **kwargs):
        serializer = WalletCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        opening = data.pop('opening_balance')
        with transaction.atomic():
            ensure_default_wallet(request.user.id)
            wallet = Wallet.objects.create(user_id=request.user.id, balance=opening, **data)
            if opening:
                LedgerEntry.objects.create(
                    wallet=wallet,
                    user_id=request.user.id,
                    kind=LedgerEntry.OPENING,
                    amount=opening,
                    balance_after=opening,
                    description='So du ban dau',
                    source_key=f'wallet-opening:{wallet.pk}',
                )
        return Response(WalletSerializer(wallet).data, status=status.HTTP_201_CREATED)

    def perform_update(self, serializer):
        wallet_id = self.get_object().pk
        current = self.get_queryset().get(pk=wallet_id)
        new_balance = self.request.data.get('balance', current.balance)
        try:
            new_balance = int(new_balance)
        except (TypeError, ValueError):
            raise ValidationError({'balance': 'Balance must be a non-negative integer.'})
        if new_balance < 0:
            raise ValidationError({'balance': 'Balance must be a non-negative integer.'})

        with transaction.atomic():
            wallet = Wallet.objects.select_for_update().get(pk=wallet_id, user_id=self.request.user.id)
            delta = new_balance - wallet.balance
            serializer.instance = wallet
            wallet = serializer.save(balance=new_balance)
            if delta:
                LedgerEntry.objects.create(
                    wallet=wallet,
                    user_id=self.request.user.id,
                    kind=LedgerEntry.ADJUSTMENT,
                    amount=delta,
                    balance_after=new_balance,
                    description='Manual balance adjustment',
                    source_key=f'wallet-adjustment:{uuid.uuid4()}',
                )

    def perform_destroy(self, instance):
        if instance.is_default:
            raise ValidationError({'detail': 'The default cash wallet cannot be archived.'})
        instance.archived = True
        instance.save(update_fields=['archived', 'updated_at'])

    @action(detail=False, methods=['get'])
    def summary(self, request):
        wallets = self.get_queryset()
        return Response({
            'total_balance': wallets.aggregate(total=Sum('balance'))['total'] or 0,
            'wallet_count': wallets.count(),
        })

    @action(detail=False, methods=['get'])
    def account(self, request):
        ensure_default_wallet(request.user.id)
        return Response({'user_id': request.user.id})

    @action(detail=True, methods=['get'])
    def ledger(self, request, pk=None):
        wallet = self.get_object()
        entries = LedgerEntry.objects.filter(wallet=wallet, user_id=request.user.id)
        return Response(LedgerSerializer(entries, many=True).data)


class IncomeView(APIView):
    def get(self, request):
        incomes = Income.objects.filter(user_id=request.user.id).select_related('wallet')
        return Response(IncomeReadSerializer(incomes, many=True).data)

    def post(self, request):
        serializer = IncomeSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        with transaction.atomic():
            existing = Income.objects.filter(
                user_id=request.user.id,
                idempotency_key=data['idempotency_key'],
            ).first()
            if existing:
                self._ensure_same_request(existing, data)
                return Response(IncomeReadSerializer(existing).data, status=status.HTTP_200_OK)

            try:
                wallet = Wallet.objects.select_for_update().get(
                    pk=data['wallet_id'], user_id=request.user.id, archived=False,
                )
            except Wallet.DoesNotExist:
                raise ValidationError({'wallet_id': 'Wallet not found.'})

            try:
                with transaction.atomic():
                    income = Income.objects.create(
                        user_id=request.user.id,
                        wallet=wallet,
                        amount=data['amount'],
                        description=data['description'],
                        idempotency_key=data['idempotency_key'],
                    )
            except IntegrityError:
                income = Income.objects.get(user_id=request.user.id, idempotency_key=data['idempotency_key'])
                self._ensure_same_request(income, data)
                return Response(IncomeReadSerializer(income).data, status=status.HTTP_200_OK)

            wallet.balance += income.amount
            wallet.save(update_fields=['balance', 'updated_at'])
            LedgerEntry.objects.create(
                wallet=wallet,
                user_id=request.user.id,
                kind=LedgerEntry.INCOME,
                amount=income.amount,
                balance_after=wallet.balance,
                description=income.description,
                source_key=f'income:{income.pk}',
            )

        return Response(IncomeReadSerializer(income).data, status=status.HTTP_201_CREATED)

    @staticmethod
    def _ensure_same_request(income, data):
        if (income.wallet_id != data['wallet_id'] or income.amount != data['amount']
                or income.description != data['description']):
            raise ValidationError({'idempotency_key': 'This key was already used for a different income.'})


class TransferView(APIView):
    def get(self, request):
        transfers = Transfer.objects.filter(
            Q(user_id=request.user.id) | Q(recipient_user_id=request.user.id),
        ).select_related('source', 'destination')
        return Response(TransferReadSerializer(transfers, many=True).data)

    def post(self, request):
        serializer = TransferSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        # JWT subject IDs can arrive as strings, while wallet.user_id is an integer.
        # Normalize before ownership checks so a valid same-account transfer is not rejected.
        sender_id = int(request.user.id)
        recipient_id = data.get('recipient_user_id', sender_id)

        if data['source_wallet_id'] == data['destination_wallet_id'] and recipient_id == sender_id:
            raise ValidationError({'destination_wallet_id': 'Source and destination wallets must differ.'})

        with transaction.atomic():
            existing = Transfer.objects.filter(
                user_id=sender_id, idempotency_key=data['idempotency_key'],
            ).first()
            if existing:
                self._ensure_same_request(existing, data, recipient_id)
                return Response(TransferReadSerializer(existing).data, status=status.HTTP_200_OK)

            wallet_ids = sorted([data['source_wallet_id'], data['destination_wallet_id']])
            locked_wallets = list(
                Wallet.objects.select_for_update().filter(pk__in=wallet_ids, archived=False).order_by('pk')
            )
            by_id = {wallet.pk: wallet for wallet in locked_wallets}
            if len(by_id) != 2:
                raise ValidationError({'wallets': 'Source or destination wallet was not found.'})
            source = by_id[data['source_wallet_id']]
            destination = by_id[data['destination_wallet_id']]
            if source.user_id != sender_id or destination.user_id != recipient_id:
                raise ValidationError({'wallets': 'Source or destination wallet was not found.'})
            if source.balance < data['amount']:
                raise ValidationError({'amount': 'Insufficient wallet balance.'})

            try:
                with transaction.atomic():
                    transfer = Transfer.objects.create(
                        user_id=sender_id,
                        recipient_user_id=recipient_id,
                        source=source,
                        destination=destination,
                        amount=data['amount'],
                        note=data['note'],
                        idempotency_key=data['idempotency_key'],
                    )
            except IntegrityError:
                transfer = Transfer.objects.get(user_id=sender_id, idempotency_key=data['idempotency_key'])
                self._ensure_same_request(transfer, data, recipient_id)
                return Response(TransferReadSerializer(transfer).data, status=status.HTTP_200_OK)

            source.balance -= data['amount']
            destination.balance += data['amount']
            source.save(update_fields=['balance', 'updated_at'])
            destination.save(update_fields=['balance', 'updated_at'])
            LedgerEntry.objects.bulk_create([
                LedgerEntry(
                    wallet=source,
                    user_id=sender_id,
                    kind=LedgerEntry.TRANSFER_OUT,
                    amount=-data['amount'],
                    balance_after=source.balance,
                    description=data['note'],
                    transfer_id=transfer.id,
                    source_key=f'transfer:{transfer.id}:out',
                ),
                LedgerEntry(
                    wallet=destination,
                    user_id=recipient_id,
                    kind=LedgerEntry.TRANSFER_IN,
                    amount=data['amount'],
                    balance_after=destination.balance,
                    description=data['note'],
                    transfer_id=transfer.id,
                    source_key=f'transfer:{transfer.id}:in',
                ),
            ])
            if recipient_id != sender_id:
                publish(
                    'wallet.transfer_completed',
                    {
                        'transfer_id': str(transfer.id),
                        'sender_user_id': sender_id,
                        'recipient_user_id': recipient_id,
                        'sender_name': data['sender_name'].strip() or f'Người dùng {sender_id}',
                        'recipient_name': data['recipient_name'].strip() or f'Người dùng {recipient_id}',
                        'source_wallet_name': source.name,
                        'destination_wallet_name': destination.name,
                        'destination_provider': destination.connection_provider,
                        'destination_identifier': destination.connection_identifier,
                        'amount': data['amount'],
                        'note': data['note'],
                    },
                    user_id=sender_id,
                )

        return Response(TransferReadSerializer(transfer).data, status=status.HTTP_201_CREATED)

    @staticmethod
    def _ensure_same_request(transfer, data, recipient_id):
        if (transfer.source_id != data['source_wallet_id']
                or transfer.destination_id != data['destination_wallet_id']
                or transfer.recipient_user_id != recipient_id
                or transfer.amount != data['amount']
                or transfer.note != data['note']):
            raise ValidationError({'idempotency_key': 'This key was already used for a different transfer.'})
