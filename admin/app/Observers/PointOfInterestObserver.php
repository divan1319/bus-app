<?php

namespace App\Observers;

use App\Models\PointOfInterest;
use Illuminate\Database\Eloquent\Model;

class PointOfInterestObserver extends BaseAuditObserver
{
    protected function entityType(): string
    {
        return 'point_of_interest';
    }

    protected function entityLabel(Model $model): string
    {
        assert($model instanceof PointOfInterest);

        return trim(sprintf('%s (%s)', $model->name, $model->category));
    }
}
