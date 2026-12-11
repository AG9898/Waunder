from calc.ops import add, mul


def test_b1_add():
    assert add(2, 2) == 4


def test_b1_add_negative():
    assert add(-1, -1) == -2


def test_b2_mul():
    assert mul(3, 3) == 9


def test_regression_mul_zero():
    assert mul(0, 0) == 0
