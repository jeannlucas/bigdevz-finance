<?php

namespace App\Actions\Spaces;

use App\Actions\Payables\GenerateObligations;
use App\Domain\Receivables\Money;
use App\Models\Space;
use Illuminate\Database\Query\Builder;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;

/** Séries do Início: previsão diária do saldo, resultado mensal e categorias do mês. */
class SpaceOverview
{
    private const MONTHS = 6;

    /**
     * Lado de cada movimentação, igual a AccountMovement::flow(). O estorno
     * fica no lado do lançamento original e abate o valor dele.
     */
    private const FLOW = <<<'SQL'
        CASE
            WHEN m.receipt_id IS NOT NULL OR m.receipt_reversal_id IS NOT NULL THEN 'in'
            WHEN m.payment_id IS NOT NULL OR m.payment_reversal_id IS NOT NULL THEN 'out'
            WHEN m.transfer_reversal_id IS NOT NULL THEN CASE WHEN m.amount_cents > 0 THEN 'out' ELSE 'in' END
            WHEN m.amount_cents < 0 THEN 'out'
            ELSE 'in'
        END
        SQL;

    /**
     * Saldo previsto ao fim de cada dia, de hoje a hoje + 30, com os valores
     * em aberto no vencimento. Vencidos e valores a informar ficam fora.
     *
     * @return list<array{date: string, balance: string}>
     */
    public function projection(Space $space, string $balance): array
    {
        $today = GenerateObligations::today();
        $until = Carbon::parse($today)->addDays(30)->toDateString();
        $incoming = $space->installments()->whereBetween('due_date', [$today, $until])
            ->whereColumn('received_cents', '<', 'amount_cents')
            ->whereHas('agreement', fn ($query) => $query->whereNull('cancelled_at'))
            ->toBase()->selectRaw('due_date AS day, SUM(amount_cents - received_cents) AS total')
            ->groupBy('due_date')->pluck('total', 'day');
        $outgoing = $space->payables()->whereBetween('due_date', [$today, $until])->whereNull('cancelled_at')
            ->whereColumn('paid_cents', '<', 'amount_cents')
            ->toBase()->selectRaw('due_date AS day, SUM(amount_cents - paid_cents) AS total')
            ->groupBy('due_date')->pluck('total', 'day');

        $cents = str_replace('.', '', $balance);
        $points = [];
        for ($day = Carbon::parse($today); $day->toDateString() <= $until; $day->addDay()) {
            $date = $day->toDateString();
            $cents = bcsub(bcadd($cents, (string) ($incoming[$date] ?? 0), 0), (string) ($outgoing[$date] ?? 0), 0);
            $points[] = ['date' => $date, 'balance' => Money::formatAggregate($cents)];
        }

        return $points;
    }

    /**
     * Entradas e saídas efetivadas nos últimos meses, incluindo o atual.
     *
     * @return list<array{month: string, inflow: string, outflow: string, net: string}>
     */
    public function monthly(Space $space): array
    {
        $first = Carbon::parse(GenerateObligations::today())->startOfMonth()->subMonths(self::MONTHS - 1);
        $rows = $this->movements($space, $first->toDateString(), $this->monthEnd())
            ->selectRaw("to_char(m.effective_date, 'YYYY-MM') AS month, ".self::FLOW.' AS flow, SUM(m.amount_cents) AS total')
            ->groupBy('month', 'flow')->get()->groupBy('month');

        $months = [];
        for ($i = 0; $i < self::MONTHS; $i++) {
            $month = $first->copy()->addMonths($i)->format('Y-m');
            $totals = ($rows[$month] ?? collect())->pluck('total', 'flow');
            $in = (string) ($totals['in'] ?? 0);
            $out = bcsub('0', (string) ($totals['out'] ?? 0), 0);
            $months[] = [
                'month' => $month,
                'inflow' => Money::formatAggregate($in),
                'outflow' => Money::formatAggregate($out),
                'net' => Money::formatAggregate(bcsub($in, $out, 0)),
            ];
        }

        return $months;
    }

    /**
     * Total efetivado no mês por categoria, no formato usado pelo resumo.
     *
     * @param  'in'|'out'  $flow
     */
    public function monthCategories(Space $space, string $flow): Collection
    {
        $total = 'SUM(m.amount_cents)'.($flow === 'out' ? ' * -1' : '');

        return $this->movements($space, Carbon::parse(GenerateObligations::today())->startOfMonth()->toDateString(), $this->monthEnd())
            ->leftJoin('payment_reversals as pr', 'pr.id', '=', 'm.payment_reversal_id')
            ->leftJoin('payments as pay', 'pay.id', '=', DB::raw('COALESCE(m.payment_id, pr.payment_id)'))
            ->leftJoin('payables as pb', 'pb.id', '=', 'pay.payable_id')
            ->leftJoin('receipt_reversals as rr', 'rr.id', '=', 'm.receipt_reversal_id')
            ->leftJoin('receipts as rc', 'rc.id', '=', DB::raw('COALESCE(m.receipt_id, rr.receipt_id)'))
            ->leftJoin('installments as i', 'i.id', '=', 'rc.installment_id')
            ->leftJoin('agreements as ag', 'ag.id', '=', 'i.agreement_id')
            ->leftJoin('categories as c', 'c.id', '=', DB::raw('COALESCE(m.category_id, pb.category_id, ag.category_id)'))
            ->leftJoin('categories as p', 'p.id', '=', 'c.parent_id')
            ->whereRaw(self::FLOW.' = ?', [$flow])
            ->selectRaw("COALESCE(c.id, 0) AS category_id, COALESCE(c.name, 'Outros / Sem categoria') AS category_name,
                COALESCE(c.icon, 'category') AS category_icon, COALESCE(c.color, '#6B7280') AS category_color,
                c.parent_id, p.name AS parent_name, p.icon AS parent_icon, p.color AS parent_color, {$total} AS total_cents")
            ->groupBy('c.id', 'c.name', 'c.icon', 'c.color', 'c.parent_id', 'p.name', 'p.icon', 'p.color')
            ->havingRaw("{$total} > 0")
            ->get();
    }

    /** Movimentações do espaço, sem o que só muda de lugar: transferências internas e câmbio. */
    private function movements(Space $space, string $from, string $to): Builder
    {
        return DB::table('account_movements as m')
            ->join('accounts as a', 'a.id', '=', 'm.account_id')
            ->leftJoin('transfer_reversals as tr', 'tr.id', '=', 'm.transfer_reversal_id')
            ->leftJoin('transfers as t', 't.id', '=', DB::raw('COALESCE(m.transfer_id, tr.transfer_id)'))
            ->where('a.space_id', $space->id)
            ->whereBetween('m.effective_date', [$from, $to])
            ->whereNull('m.wise_conversion_id')
            ->where(fn (Builder $query) => $query->whereNull('t.id')
                ->orWhereRaw('COALESCE(t.destination_space_id, t.space_id) <> t.space_id'));
    }

    private function monthEnd(): string
    {
        return Carbon::parse(GenerateObligations::today())->endOfMonth()->toDateString();
    }
}
