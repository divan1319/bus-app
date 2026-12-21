<?php

namespace App\Policies;

use App\Enums\AdminRole;
use App\Models\User;

class UserPolicy
{
    public function viewAny(User $user): bool
    {
        return $user->canManageUsers();
    }

    public function view(User $user, User $model): bool
    {
        return $user->canManageUsers();
    }

    public function create(User $user): bool
    {
        return $user->canManageUsers();
    }

    public function update(User $user, User $model): bool
    {
        return $user->canManageUsers();
    }

    public function delete(User $user, User $model): bool
    {
        if (! $user->canManageUsers()) {
            return false;
        }

        if ((int) $user->getKey() === (int) $model->getKey()) {
            return false;
        }

        if (self::isLastSuperAdmin($model)) {
            return false;
        }

        return true;
    }

    public function deleteAny(User $user): bool
    {
        return $user->canManageUsers();
    }

    public static function isLastSuperAdmin(User $model): bool
    {
        if ($model->role !== AdminRole::SuperAdmin) {
            return false;
        }

        return User::query()
            ->where('role', AdminRole::SuperAdmin->value)
            ->count() <= 1;
    }
}
