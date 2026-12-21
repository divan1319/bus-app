<?php

namespace App\Providers;

use App\Models\AuditLog;
use App\Models\PointOfInterest;
use App\Models\Route;
use App\Models\RouteVariant;
use App\Models\Stop;
use App\Models\User;
use App\Observers\PointOfInterestObserver;
use App\Observers\RouteObserver;
use App\Observers\RouteVariantObserver;
use App\Observers\StopObserver;
use App\Observers\UserObserver;
use App\Policies\AuditLogPolicy;
use App\Policies\PointOfInterestPolicy;
use App\Policies\RoutePolicy;
use App\Policies\RouteVariantPolicy;
use App\Policies\StopPolicy;
use App\Policies\UserPolicy;
use Illuminate\Support\Facades\Gate;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        Gate::policy(Route::class, RoutePolicy::class);
        Gate::policy(RouteVariant::class, RouteVariantPolicy::class);
        Gate::policy(Stop::class, StopPolicy::class);
        Gate::policy(PointOfInterest::class, PointOfInterestPolicy::class);
        Gate::policy(User::class, UserPolicy::class);
        Gate::policy(AuditLog::class, AuditLogPolicy::class);

        Route::observe(RouteObserver::class);
        RouteVariant::observe(RouteVariantObserver::class);
        Stop::observe(StopObserver::class);
        PointOfInterest::observe(PointOfInterestObserver::class);
        User::observe(UserObserver::class);
    }
}
