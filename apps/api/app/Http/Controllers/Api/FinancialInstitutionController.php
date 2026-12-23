<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Account;
use App\Models\Card;
use App\Models\FinancialInstitution;
use App\Models\Space;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class FinancialInstitutionController extends Controller
{
    private function authorizedSpace(Request $request, string $spaceId): Space
    {
        return $request->user()->spaces()->findOrFail($spaceId);
    }

    public function index(Request $request, string $space): JsonResponse
    {
        $authorizedSpace = $this->authorizedSpace($request, $space);

        $institutions = FinancialInstitution::query()
            ->where('space_id', $authorizedSpace->id)
            ->with([
                'accounts:id,space_id,financial_institution_id,name,bank_id',
                'cards:id,space_id,financial_institution_id,name,due_day',
                'pluggyItems:id,user_id,financial_institution_id,pluggy_item_id,institution_name,status,last_synced_at',
            ])
            ->orderBy('name')
            ->get();

        return response()->json(['data' => $institutions]);
    }

    public function store(Request $request, string $space): JsonResponse
    {
        $authorizedSpace = $this->authorizedSpace($request, $space);

        $validated = $request->validate([
            'name' => ['required', 'string', 'max:120'],
            'catalog_code' => ['nullable', 'string', 'max:64'],
            'logo_key' => ['nullable', 'string', 'max:64'],
        ]);

        $institution = FinancialInstitution::query()->firstOrCreate(
            [
                'space_id' => $authorizedSpace->id,
                'name' => trim($validated['name']),
            ],
            [
                'catalog_code' => $validated['catalog_code'] ?? null,
                'logo_key' => $validated['logo_key'] ?? null,
                'status' => 'active',
            ],
        );

        return response()->json(['data' => $institution], $institution->wasRecentlyCreated ? 201 : 200);
    }

    public function update(Request $request, string $space, FinancialInstitution $institution): JsonResponse
    {
        $authorizedSpace = $this->authorizedSpace($request, $space);
        if ($institution->space_id !== $authorizedSpace->id) {
            return response()->json(['message' => 'Instituição não encontrada.'], 404);
        }

        $validated = $request->validate([
            'name' => ['sometimes', 'required', 'string', 'max:120'],
            'catalog_code' => ['nullable', 'string', 'max:64'],
            'status' => ['sometimes', 'string', 'in:active,inactive'],
        ]);

        $institution->update($validated);

        return response()->json(['data' => $institution->fresh()]);
    }

    public function attach(Request $request, string $space, FinancialInstitution $institution): JsonResponse
    {
        $authorizedSpace = $this->authorizedSpace($request, $space);
        if ($institution->space_id !== $authorizedSpace->id) {
            return response()->json(['message' => 'Instituição não encontrada.'], 404);
        }

        $validated = $request->validate([
            'account_id' => ['nullable', 'integer'],
            'card_id' => ['nullable', 'integer'],
        ]);

        if (! empty($validated['account_id'])) {
            $account = Account::query()
                ->where('space_id', $authorizedSpace->id)
                ->findOrFail($validated['account_id']);
            $account->financial_institution_id = $institution->id;
            $account->save();
        }

        if (! empty($validated['card_id'])) {
            $card = Card::query()
                ->where('space_id', $authorizedSpace->id)
                ->findOrFail($validated['card_id']);
            $card->financial_institution_id = $institution->id;
            $card->save();
        }

        return response()->json([
            'data' => $institution->fresh()->load(['accounts', 'cards']),
        ]);
    }
}
