<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations strictly on the pgsql connection (admin schema).
     */
    public function up(): void
    {
        Schema::connection('pgsql')->create('audit_logs', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->string('action', 40)->index();
            $table->string('entity_type', 80)->index();
            $table->string('entity_id', 64)->nullable();
            $table->string('entity_label', 255);
            $table->jsonb('changes')->nullable();
            $table->timestamp('created_at')->useCurrent()->index();
        });
    }

    /**
     * Reverse the migrations strictly on the pgsql connection (admin schema).
     */
    public function down(): void
    {
        Schema::connection('pgsql')->dropIfExists('audit_logs');
    }
};
