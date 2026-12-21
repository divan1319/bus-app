<?php

namespace App\Policies;

use App\Models\RouteVariant;
use App\Models\User;

class RouteVariantPolicy
{
    public function viewAny(User $user): bool
    {
        return true;
    }

    public function view(User $user, RouteVariant $routeVariant): bool
    {
        return true;
    }

    public function create(User $user): bool
    {
        return $user->canManageTransit();
    }

    public function update(User $user, RouteVariant $routeVariant): bool
    {
        return $user->canManageTransit();
    }

    public function delete(User $user, RouteVariant $routeVariant): bool
    {
        return $user->canManageTransit();
    }

    public function deleteAny(User $user): bool
    {
        return $user->canManageTransit();
    }
}
