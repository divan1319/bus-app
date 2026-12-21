<?php

namespace Tests\Feature;

use Tests\TestCase;

class ExampleTest extends TestCase
{
    public function test_root_redirects_to_admin_panel(): void
    {
        $response = $this->get('/');

        $response->assertRedirect('/admin');
    }

    public function test_admin_login_renders_with_local_leaflet_assets(): void
    {
        $response = $this->get('/admin/login');

        $response->assertOk();
        $response->assertSee('/vendor/leaflet/leaflet.css', false);
        $response->assertSee('/vendor/leaflet/leaflet.js', false);
    }
}
