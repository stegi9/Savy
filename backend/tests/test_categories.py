"""
Test suite for category endpoints.
"""
import pytest
from fastapi.testclient import TestClient

from .test_auth import test_client, override_get_db


class TestCategories:
    """Test category CRUD operations."""
    
    @pytest.fixture(autouse=True)
    def setup(self, test_client):
        """Setup: create authenticated user."""
        self.client = test_client
        
        # Register and get token
        response = self.client.post(
            "/api/v1/auth/register",
            json={
                "email": "test@example.com",
                "password": "testpass123",
                "full_name": "Test User"
            }
        )
        self.token = response.json()["access_token"]
        self.headers = {"Authorization": f"Bearer {self.token}"}
    
    def test_get_categories_empty(self):
        """Test getting categories when none exist."""
        response = self.client.get(
            "/api/v1/categories",
            headers=self.headers
        )
        
        assert response.status_code == 200
        data = response.json()
        # Should have default system categories
        assert isinstance(data, list)
    
    def test_create_category(self):
        """Test creating a new category."""
        response = self.client.post(
            "/api/v1/categories",
            headers=self.headers,
            json={
                "name": "Test Category",
                "icon": "shopping_cart",
                "color": "#FF5733",
                "budget_monthly": 500.0
            }
        )
        
        assert response.status_code == 200
        data = response.json()
        assert data["name"] == "Test Category"
        assert data["icon"] == "shopping_cart"
        assert "id" in data
    
    def test_create_category_no_auth(self):
        """Test creating category without authentication."""
        response = self.client.post(
            "/api/v1/categories",
            json={
                "name": "Test Category",
                "icon": "shopping_cart",
                "color": "#FF5733"
            }
        )
        
        assert response.status_code == 403
    
    def test_update_category(self):
        """Test updating a category."""
        # Create category first
        create_response = self.client.post(
            "/api/v1/categories",
            headers=self.headers,
            json={
                "name": "Original Name",
                "icon": "shopping_cart",
                "color": "#FF5733"
            }
        )
        category_id = create_response.json()["id"]
        
        # Update category
        response = self.client.put(
            f"/api/v1/categories/{category_id}",
            headers=self.headers,
            json={
                "name": "Updated Name",
                "icon": "restaurant",
                "color": "#00FF00"
            }
        )
        
        assert response.status_code == 200
        data = response.json()
        assert data["name"] == "Updated Name"
        assert data["icon"] == "restaurant"
    
    def test_delete_category(self):
        """Test deleting a category."""
        # Create category first
        create_response = self.client.post(
            "/api/v1/categories",
            headers=self.headers,
            json={
                "name": "To Delete",
                "icon": "shopping_cart",
                "color": "#FF5733"
            }
        )
        category_id = create_response.json()["id"]
        
        # Delete category
        response = self.client.delete(
            f"/api/v1/categories/{category_id}",
            headers=self.headers
        )
        
        assert response.status_code == 200
        assert response.json()["success"] is True
    
    def test_delete_nonexistent_category(self):
        """Test deleting non-existent category."""
        response = self.client.delete(
            "/api/v1/categories/nonexistent-id",
            headers=self.headers
        )
        
        assert response.status_code == 404

