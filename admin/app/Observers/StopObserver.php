<?php

namespace App\Observers;

use App\Models\Stop;
use Illuminate\Database\Eloquent\Model;

class StopObserver extends BaseAuditObserver
{
    protected function entityType(): string
    {
        return 'stop';
    }

    protected function entityLabel(Model $model): string
    {
        assert($model instanceof Stop);

        return (string) ($model->name ?: "Parada #{$model->getKey()}");
    }
}
