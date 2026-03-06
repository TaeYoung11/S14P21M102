use actix_web::{web, App, HttpServer, HttpResponse};

#[actix_web::main]
async fn main() -> std::io::Result<()> {
    return HttpServer::new(|| {
        App::new()
            .route("/health", web::get().to(|| async {
                HttpResponse::Ok().body("Backend OK")
            }))
    })
    .bind("127.0.0.1:8080")?
    .run()
    .await;
}