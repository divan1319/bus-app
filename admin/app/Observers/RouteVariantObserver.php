<?php

namespace App\Observers;

use App\Models\RouteVariant;
use Illuminate\Database\Eloquent\Model;

class RouteVariantObserver extends BaseAuditObserver
{
    protected function entityType(): string
    {
        return 'route_variant';
    }

    protected function entityLabel(Model $model): string
    {
        assert($model instanceof RouteVariant);

        return trim(sprintf('%s (%s)', $model->label ?: "Variante #{$model->getKey()}", $model->direction));
    }
}
