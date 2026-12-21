<?php

namespace App\Policies;

use App\Models\PointOfInterest;
use App\Models\User;

class PointOfInterestPolicy
{
    public function viewAny(User $user): bool
    {
        return true;
    }

    public function view(User $user, PointOfInterest $pointOfInterest): bool
    {
        return true;
    }

    public function create(User $user): bool
    {
        return $user->canManageTransit();
    }

    public function update(User $user, PointOfInterest $pointOfInterest): bool
    {
        return $user->canManageTransit();
    }

    public function delete(User $user, PointOfInterest $pointOfInterest): bool
    {
        return $user->canManageTransit();
    }

    public function deleteAny(User $user): bool
    {
        return $user->canManageTransit();
    }
}
