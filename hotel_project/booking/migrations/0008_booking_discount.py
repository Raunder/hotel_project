"""Миграция 0008: поля скидки в бронировании."""

from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0007_roles'),
    ]

    operations = [
        migrations.AddField(
            model_name='booking',
            name='discount_percent',
            field=models.DecimalField(
                decimal_places=2, default=0, max_digits=5,
                verbose_name='Скидка, %',
            ),
        ),
        migrations.AddField(
            model_name='booking',
            name='discount_amount',
            field=models.DecimalField(
                decimal_places=2, default=0, max_digits=12,
                verbose_name='Сумма скидки',
            ),
        ),
        migrations.AlterField(
            model_name='bookingroom',
            name='price_at_booking',
            field=models.DecimalField(
                decimal_places=2, max_digits=10,
                verbose_name='Цена за ночь на момент бронирования',
            ),
        ),
    ]
