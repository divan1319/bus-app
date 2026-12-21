<?php

namespace App\Observers;

use App\Models\Route;
use Illuminate\Database\Eloquent\Model;

class RouteObserver extends BaseAuditObserver
{
    protected function entityType(): string
    {
        return 'route';
    }

    protected function entityLabel(Model $model): string
    {
        assert($model instanceof Route);

        return trim(sprintf('%s · %s', $model->code, $model->name));
    }
}
