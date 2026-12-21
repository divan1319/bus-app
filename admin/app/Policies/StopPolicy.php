<?php

namespace App\Policies;

use App\Models\Stop;
use App\Models\User;

class StopPolicy
{
    public function viewAny(User $user): bool
    {
        return true;
    }

    public function view(User $user, Stop $stop): bool
    {
        return true;
    }

    public function create(User $user): bool
    {
        return $user->canManageTransit();
    }

    public function update(User $user, Stop $stop): bool
    {
        return $user->canManageTransit();
    }

    public function delete(User $user, Stop $stop): bool
    {
        return $user->canManageTransit();
    }

    public function deleteAny(User $user): bool
    {
        return $user->canManageTransit();
    }
}
