<?php

namespace Database\Seeders;

use App\Enums\AdminRole;
use App\Models\User;
use Illuminate\Database\Seeder;

class AdminUserSeeder extends Seeder
{
    /**
     * Seed the default administrator account idempotently in the admin schema.
     */
    public function run(): void
    {
        $email = (string) env('ADMIN_DEFAULT_EMAIL', 'admin@busapp.org');
        $password = (string) env('ADMIN_DEFAULT_PASSWORD', 'busapp-admin');

        User::query()->updateOrCreate(
            ['email' => $email],
            [
                'name' => 'Administrador',
                'role' => AdminRole::SuperAdmin,
                'password' => $password,
                'email_verified_at' => now(),
            ],
        );
    }
}
