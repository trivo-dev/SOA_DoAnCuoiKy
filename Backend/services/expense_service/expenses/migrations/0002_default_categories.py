from django.db import migrations


DEFAULT_CATEGORIES = [
    ('food', 'Ăn uống', 'restaurant', '#D36020'),
    ('transport', 'Đi lại', 'directions_bus', '#4384A6'),
    ('shopping', 'Mua sắm', 'shopping_bag', '#A85B76'),
    ('bills', 'Hóa đơn', 'receipt_long', '#9A8435'),
    ('entertainment', 'Giải trí', 'movie', '#A03237'),
    ('health', 'Sức khỏe', 'medical_services', '#398360'),
    ('other', 'Khác', 'more_horiz', '#7A736B'),
]


def add_default_categories(apps, schema_editor):
    Category = apps.get_model('expenses', 'Category')
    for slug, name, icon, color in DEFAULT_CATEGORIES:
        Category.objects.update_or_create(
            slug=slug,
            defaults={'name': name, 'icon': icon, 'color': color, 'is_default': True},
        )


class Migration(migrations.Migration):
    dependencies = [('expenses', '0001_initial')]

    operations = [migrations.RunPython(add_default_categories, migrations.RunPython.noop)]
