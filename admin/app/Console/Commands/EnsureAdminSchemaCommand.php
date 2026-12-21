<?php

namespace App\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;
use InvalidArgumentException;

class EnsureAdminSchemaCommand extends Command
{
    protected $signature = 'admin:ensure-schema {--schema= : PostgreSQL schema name to ensure (defaults to DB_SCHEMA)}';

    protected $description = 'Ensure the PostgreSQL schema used by the Laravel admin panel exists without touching the public schema.';

    public function handle(): int
    {
        $schema = $this->option('schema') ?: (string) config('database.connections.pgsql.search_path', 'admin');

        if (! preg_match('/^[a-zA-Z_][a-zA-Z0-9_]*$/', $schema)) {
            throw new InvalidArgumentException("Nombre de esquema PostgreSQL inválido: [{$schema}].");
        }

        if ($schema === 'public') {
            $this->error('Por seguridad, el panel admin no debe ejecutarse en el esquema public.');

            return self::FAILURE;
        }

        // Execute on the transit (public) connection so creation works even before the admin schema exists.
        DB::connection('transit')->statement(sprintf('CREATE SCHEMA IF NOT EXISTS "%s"', $schema));

        $this->info("Esquema PostgreSQL [{$schema}] verificado correctamente.");

        return self::SUCCESS;
    }
}
