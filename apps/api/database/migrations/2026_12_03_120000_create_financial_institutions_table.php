<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('financial_institutions', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('space_id')->constrained('spaces')->cascadeOnDelete();
            $table->string('name', 120);
            $table->string('catalog_code', 64)->nullable();
            $table->string('logo_key', 64)->nullable();
            $table->string('status', 24)->default('active');
            $table->timestamps();

            $table->unique(['space_id', 'name']);
            $table->index(['space_id', 'catalog_code']);
        });

        Schema::table('accounts', function (Blueprint $table): void {
            $table->foreignId('financial_institution_id')
                ->nullable()
                ->after('bank_id')
                ->constrained('financial_institutions')
                ->nullOnDelete();
        });

        Schema::table('cards', function (Blueprint $table): void {
            $table->foreignId('financial_institution_id')
                ->nullable()
                ->after('space_id')
                ->constrained('financial_institutions')
                ->nullOnDelete();
        });

        Schema::table('pluggy_items', function (Blueprint $table): void {
            $table->foreignId('financial_institution_id')
                ->nullable()
                ->after('user_id')
                ->constrained('financial_institutions')
                ->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('pluggy_items', function (Blueprint $table): void {
            $table->dropConstrainedForeignId('financial_institution_id');
        });

        Schema::table('cards', function (Blueprint $table): void {
            $table->dropConstrainedForeignId('financial_institution_id');
        });

        Schema::table('accounts', function (Blueprint $table): void {
            $table->dropConstrainedForeignId('financial_institution_id');
        });

        Schema::dropIfExists('financial_institutions');
    }
};
