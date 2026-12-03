import pytest
from src.metrics.emodel import delay_impairment, loss_impairment, r_to_mos, score_call


def test_r_to_mos_boundaries():
    assert r_to_mos(-10.0) == 1.0
    assert r_to_mos(0.0) == 1.0
    assert r_to_mos(100.0) == 4.5
    assert r_to_mos(120.0) == 4.5


def test_r_to_mos_monotonic():
    scores = [r_to_mos(r) for r in range(10, 101, 5)]
    assert all(a < b for a, b in zip(scores, scores[1:]))


def test_delay_impairment_knee_at_177_3ms():
    assert delay_impairment(100.0) == pytest.approx(2.4, abs=1e-4)
    d_low = delay_impairment(170.0) - delay_impairment(160.0)
    d_high = delay_impairment(210.0) - delay_impairment(200.0)
    assert d_low == pytest.approx(0.24, abs=1e-4)
    assert d_high == pytest.approx(1.34, abs=1e-4)


def test_clean_call_gives_toll_quality():
    res = score_call(owd_mean_ms=2.0, jitter_buffer_ms=80.0, effective_loss_pct=0.0)
    assert res.total_delay_ms == 102.0
    assert res.r_factor == pytest.approx(90.75, abs=0.05)
    assert res.mos >= 4.35
    assert res.quality == "Good"


def test_fifo_congestion_call_degrades_severely():
    res = score_call(owd_mean_ms=33.4, jitter_buffer_ms=80.0, effective_loss_pct=26.7)
    assert res.r_factor < 45.0
    assert res.mos < 2.3
    assert res.quality == "Unusable"


def test_loss_impairment_clamps_out_of_range():
    assert loss_impairment(-5.0) == 0.0
    assert loss_impairment(150.0) == pytest.approx(95.0 * (100.0 / 125.1), abs=1e-4)
