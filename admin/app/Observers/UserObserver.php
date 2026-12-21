<?php

namespace App\Observers;

use App\Models\User;
use Illuminate\Database\Eloquent\Model;

class UserObserver extends BaseAuditObserver
{
    protected function entityType(): string
    {
        return 'user';
    }

    protected function entityLabel(Model $model): string
    {
        assert($model instanceof User);

        return trim(sprintf('%s <%s>', $model->name, $model->email));
    }
}
