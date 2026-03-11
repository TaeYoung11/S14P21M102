pipeline {
    agent any

    environment {
        COMPOSE_PROJECT = 'ar-navigation'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Build') {
            steps {
                sh 'docker compose build --no-cache'
            }
        }

        stage('Test') {
            steps {
                sh 'docker compose up -d ai'
                sh 'sleep 15'
                sh 'docker compose exec ai curl -f http://localhost:8000/health || exit 1'
                sh 'docker compose down'
            }
        }

        stage('Deploy') {
            when {
                branch 'master'
            }
            steps {
                sh 'docker compose down || true'
                sh 'docker compose up -d'
                sh 'sleep 30'
                sh 'docker compose exec nginx curl -f http://backend:8080/health || exit 1'
                echo 'Deploy complete - nginx(80) -> backend(8080) -> ai(8000)'
            }
        }
    }

    post {
        failure {
            sh 'docker compose down || true'
        }
    }
}
