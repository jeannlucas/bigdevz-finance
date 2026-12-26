<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('pluggy_connections', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('label', 80)->default('Meu Pluggy');
            $table->text('client_id_encrypted')->nullable();
            $table->text('client_secret_encrypted')->nullable();
            $table->unsignedInteger('credentials_version')->default(1);
            $table->unsignedInteger('encryption_key_version')->default(1);
            $table->boolean('is_active')->default(true);
            $table->timestamp('last_validated_at')->nullable();
            $table->string('last_error_code', 64)->nullable();
            $table->timestamp('disabled_at')->nullable();
            $table->timestamp('revoked_at')->nullable();
            $table->timestamps();

            $table->index('user_id');
        });

        Schema::create('pluggy_items', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('pluggy_connection_id')->constrained('pluggy_connections')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('pluggy_item_id', 64);
            $table->unsignedInteger('connector_id')->nullable();
            $table->string('institution_name', 120)->nullable();
            $table->string('status', 40)->default('PENDING');
            $table->string('execution_status', 40)->nullable();
            $table->timestamp('consent_expires_at')->nullable();
            $table->timestamp('next_auto_sync_at')->nullable();
            $table->timestamp('last_synced_at')->nullable();
            $table->timestamp('revoked_at')->nullable();
            $table->timestamps();

            $table->unique(['user_id', 'pluggy_item_id']);
            $table->index(['pluggy_connection_id', 'revoked_at']);
        });

        Schema::create('pluggy_account_links', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('pluggy_item_id')->constrained('pluggy_items')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('space_id')->constrained()->cascadeOnDelete();
            $table->foreignId('account_id')->nullable()->constrained()->cascadeOnDelete();
            $table->foreignId('card_id')->nullable()->constrained()->cascadeOnDelete();
            $table->string('pluggy_account_id', 64);
            $table->string('pluggy_account_name', 120);
            $table->string('pluggy_account_type', 30);
            $table->string('pluggy_account_subtype', 40)->nullable();
            $table->bigInteger('external_balance_cents')->nullable();
            $table->timestamp('external_balance_at')->nullable();
            $table->date('import_from_date')->nullable();
            $table->date('last_imported_tx_date')->nullable();
            $table->string('last_cursor', 255)->nullable();
            $table->boolean('is_active')->default(true);
            $table->timestamps();

            $table->unique(['pluggy_item_id', 'pluggy_account_id']);
            $table->index(['space_id', 'is_active']);
        });

        Schema::create('external_transaction_identities', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('space_id')->constrained()->restrictOnDelete();
            $table->foreignId('account_id')->nullable()->constrained()->restrictOnDelete();
            $table->foreignId('card_id')->nullable()->constrained()->restrictOnDelete();
            $table->string('provider', 20)->default('pluggy');
            $table->string('external_tx_id', 120);
            $table->string('fingerprint_hash', 64);
            $table->string('status', 20)->default('pending');
            $table->foreignId('reconciled_transaction_id')->nullable()->constrained('reconciled_transactions')->nullOnDelete();
            $table->timestamps();

            $table->unique(['space_id', 'provider', 'external_tx_id'], 'ext_tx_identities_space_provider_tx_unique');
            $table->index(['space_id', 'fingerprint_hash']);
        });

        Schema::create('pluggy_imported_transactions', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('space_id')->constrained()->restrictOnDelete();
            $table->foreignId('account_id')->nullable()->constrained()->restrictOnDelete();
            $table->foreignId('card_id')->nullable()->constrained()->restrictOnDelete();
            $table->foreignId('pluggy_account_link_id')->nullable()->constrained('pluggy_account_links')->nullOnDelete();
            $table->foreignId('external_identity_id')->nullable()->constrained('external_transaction_identities')->nullOnDelete();
            $table->string('pluggy_transaction_id', 120);
            $table->bigInteger('amount_cents');
            $table->string('raw_amount_text', 40);
            $table->string('currency_code', 10)->default('BRL');
            $table->bigInteger('original_amount_cents')->nullable();
            $table->string('original_raw_amount_text', 40)->nullable();
            $table->string('original_currency_code', 10)->nullable();
            $table->string('brl_conversion_provenance', 64)->nullable();
            $table->string('type', 10);
            $table->date('posted_at');
            $table->string('description', 255);
            $table->string('pluggy_status', 20)->default('POSTED');
            $table->string('inbox_status', 20)->default('pending');
            $table->string('review_reason', 64)->nullable();
            $table->foreignId('reconciled_transaction_id')->nullable()->constrained('reconciled_transactions')->nullOnDelete();
            $table->foreignId('possible_duplicate_of_movement_id')->nullable()->constrained('account_movements')->nullOnDelete();
            $table->unsignedBigInteger('possible_transfer_tx_id')->nullable();
            $table->json('metadata_json')->nullable();
            $table->timestamps();

            $table->unique(['space_id', 'pluggy_transaction_id'], 'pluggy_imported_space_tx_unique');
            $table->index(['space_id', 'inbox_status', 'posted_at']);
        });

        Schema::create('transfer_reconciliation_links', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('space_id')->constrained()->restrictOnDelete();
            $table->foreignId('transfer_id')->constrained('transfers')->restrictOnDelete();
            $table->foreignId('imported_transaction_id')->constrained('pluggy_imported_transactions')->restrictOnDelete();
            $table->string('leg_role', 30);
            $table->timestamps();

            $table->unique('imported_transaction_id');
            $table->unique(['transfer_id', 'leg_role']);
        });

        Schema::create('pluggy_sync_logs', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('pluggy_connection_id')->nullable()->constrained('pluggy_connections')->nullOnDelete();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('pluggy_item_id')->nullable()->constrained('pluggy_items')->nullOnDelete();
            $table->string('trigger', 20)->default('manual');
            $table->string('status', 20)->default('running');
            $table->unsignedInteger('accounts_updated')->default(0);
            $table->unsignedInteger('transactions_imported')->default(0);
            $table->unsignedInteger('pending_count')->default(0);
            $table->unsignedInteger('review_count')->default(0);
            $table->string('error_code', 64)->nullable();
            $table->string('error_message', 255)->nullable();
            $table->json('diagnostics_json')->nullable();
            $table->timestamp('started_at')->nullable();
            $table->timestamp('finished_at')->nullable();
            $table->timestamps();

            $table->index(['user_id', 'created_at']);
        });

        Schema::table('reconciled_transactions', function (Blueprint $table): void {
            $table->string('source', 20)->default('ofx')->after('fitid');
            $table->foreignId('external_identity_id')->nullable()->after('source')->constrained('external_transaction_identities')->nullOnDelete();
            $table->foreignId('transfer_id')->nullable()->after('external_identity_id')->constrained('transfers')->nullOnDelete();
            $table->string('fitid', 255)->nullable()->change();
        });
    }

    public function down(): void
    {
        Schema::table('reconciled_transactions', function (Blueprint $table): void {
            $table->dropConstrainedForeignId('transfer_id');
            $table->dropConstrainedForeignId('external_identity_id');
            $table->dropColumn('source');
        });

        Schema::dropIfExists('pluggy_sync_logs');
        Schema::dropIfExists('transfer_reconciliation_links');
        Schema::dropIfExists('pluggy_imported_transactions');
        Schema::dropIfExists('external_transaction_identities');
        Schema::dropIfExists('pluggy_account_links');
        Schema::dropIfExists('pluggy_items');
        Schema::dropIfExists('pluggy_connections');
    }
};
