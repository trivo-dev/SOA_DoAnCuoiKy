"""Report Service integration scenarios exercised through API Gateway."""

from datetime import date

from conftest import auth


def test_TC_RP_01_report_service_is_registered(api):
    response = api.get('/api/services/')
    assert response.status_code == 200, response.text
    services = {item['name']: item['status'] for item in response.json()}
    assert services.get('report-service') == 'UP', services


def test_TC_RP_02_summary_requires_authentication(api):
    assert api.get('/api/summary/').status_code == 401


def test_TC_RP_03_month_summary_contract(api, user_a):
    response = api.get('/api/summary/?period=month&date=2026-12-17', headers=auth(user_a['token']))
    assert response.status_code == 200, response.text
    body = response.json()
    assert body['period'] == 'month'
    assert body['start_date'] == '2026-12-01'
    assert body['end_date'] == '2026-12-31'
    assert set(body) == {'period', 'start_date', 'end_date', 'total', 'previous_total', 'by_category', 'daily'}


def test_TC_RP_04_daily_summary_is_user_scoped(api, user_a):
    selected = date.today().isoformat()
    response = api.get(f'/api/summary/daily/?date={selected}', headers=auth(user_a['token']))
    assert response.status_code == 200, response.text
    body = response.json()
    assert body['period'] == 'day'
    assert body['start_date'] == selected
    assert body['end_date'] == selected
    assert body['total'] == '0.00'
    assert body['by_category'] == []


def test_TC_RP_05_budget_crud_and_owner_isolation(api, user_a, user_b):
    month = date.today().replace(day=1).isoformat()
    created = api.post(
        '/api/budgets/',
        headers=auth(user_a['token']),
        json={
            'month': month,
            'category_id': 'integration-test',
            'category_name': 'Kiểm thử',
            'limit_amount': '250000.00',
        },
    )
    assert created.status_code == 201, created.text
    budget = created.json()
    assert budget['spent'] == '0.00'
    assert budget['percentage'] == 0

    detail_url = f"/api/budgets/{budget['id']}/"
    assert api.get(detail_url, headers=auth(user_b['token'])).status_code == 404
    updated = api.put(
        detail_url,
        headers=auth(user_a['token']),
        json={
            'month': month,
            'category_id': 'integration-test',
            'category_name': 'Kiểm thử',
            'limit_amount': '300000.00',
        },
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()['limit_amount'] == '300000.00'
    listed = api.get(f'/api/budgets/?month={month[:7]}', headers=auth(user_a['token']))
    assert listed.status_code == 200, listed.text
    assert any(item['id'] == budget['id'] for item in listed.json())

    deleted = api.delete(detail_url, headers=auth(user_a['token']))
    assert deleted.status_code == 204
