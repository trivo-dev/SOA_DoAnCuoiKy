import io
from pathlib import Path

from django.core.files.base import ContentFile
from PIL import Image, ImageOps, UnidentifiedImageError
from rest_framework import serializers

from receipts.models import Receipt

MAX_RECEIPT_SIZE_MB = 10
MAX_RECEIPT_DIMENSION = 1800
RECEIPT_JPEG_QUALITY = 82


class ReceiptSerializer(serializers.ModelSerializer):
    class Meta:
        model = Receipt
        fields = ['id', 'image', 'created_at']
        read_only_fields = ['id', 'created_at']

    def validate_image(self, value):
        if value.size > MAX_RECEIPT_SIZE_MB * 1024 * 1024:
            raise serializers.ValidationError(f'Ảnh hóa đơn không được vượt quá {MAX_RECEIPT_SIZE_MB}MB.')

        try:
            value.seek(0)
            with Image.open(value) as source:
                image = ImageOps.exif_transpose(source)
                image.thumbnail(
                    (MAX_RECEIPT_DIMENSION, MAX_RECEIPT_DIMENSION),
                    Image.Resampling.LANCZOS,
                )
                if image.mode in ('RGBA', 'LA') or (image.mode == 'P' and 'transparency' in image.info):
                    rgba = image.convert('RGBA')
                    flattened = Image.new('RGB', rgba.size, 'white')
                    flattened.paste(rgba, mask=rgba.getchannel('A'))
                    image = flattened
                else:
                    image = image.convert('RGB')

                output = io.BytesIO()
                image.save(output, format='JPEG', quality=RECEIPT_JPEG_QUALITY, optimize=True)
        except (UnidentifiedImageError, OSError, ValueError) as error:
            raise serializers.ValidationError('Ảnh hóa đơn không hợp lệ.') from error

        compressed_name = f'{Path(value.name).stem}.jpg'
        return ContentFile(output.getvalue(), name=compressed_name)


class ReceiptStatsSerializer(serializers.Serializer):
    total = serializers.IntegerField()
    today = serializers.IntegerField()
